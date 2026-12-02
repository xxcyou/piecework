import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/services/backup_service.dart';
import '../../data/services/crypto_worker.dart';
import '../../data/services/secure_backup_service.dart';
import '../../data/services/share_code_service.dart';
import '../../data/services/share_history.dart';
import '../../providers/db_providers.dart';
import '../widgets/share_widgets.dart';

/// 生成分享码：把当前数据加密打包 → 分片传图床 → 换一个分享码
class ShareCodePage extends ConsumerStatefulWidget {
  const ShareCodePage({super.key});

  @override
  ConsumerState<ShareCodePage> createState() => _ShareCodePageState();
}

class _ShareCodePageState extends ConsumerState<ShareCodePage> {
  final TextEditingController _pwCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  bool _busy = false;
  double? _progress;
  String _stage = '';
  ShareCreated? _created;
  String? _error;
  bool _useSaved = true;

  @override
  void initState() {
    super.initState();
    // 首帧渲染完再读配置，别让「点进来」等 I/O
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkSaved());
  }

  Future<void> _checkSaved() async {
    final cfg = await SecureBackupService.instance.load();
    if (!mounted) return;
    setState(() => _useSaved = cfg.keyB64.isNotEmpty);
  }

  @override
  void dispose() {
    _pwCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
      _stage = '打包数据…';
    });
    try {
      // 1) 打包（数据库 + 照片）
      final zip = await BackupService(ref.read(isarProvider)).createBackup();

      // 2) 加密（有保存的密钥就直接用，否则用输入的密码）
      final Uint8ListLike enc;
      if (_useSaved) {
        enc = await SecureBackupService.instance.encryptWithSavedKey(zip);
      } else {
        final pw = _pwCtrl.text.trim();
        if (pw.length < 6) {
          throw const FormatException('密码至少 6 位（恢复时要输同一个）');
        }
        enc = await encryptInBackground(zip, pw);
      }

      // 3) 分片上传 + 换分享码
      final created = await ShareCodeService.instance.create(
        enc,
        note: _noteCtrl.text,
        onStage: (p, stage) {
          if (!mounted) return;
          setState(() {
            _progress = p;
            _stage = stage;
          });
        },
      );
      // 记到本地历史（忘了复制还能回来找）
      await ShareHistoryService.instance.add(ShareHistoryItem(
        code: created.code,
        createdAt: DateTime.now(),
        size: created.size,
        partCount: created.partCount,
        note: _noteCtrl.text.trim(),
        expiresAt: created.expiresAt,
        deleteToken: created.deleteToken,
      ));
      if (!mounted) return;
      setState(() {
        _created = created;
        _busy = false;
        _stage = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
        _progress = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('生成分享码')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          ShareInfoBanner(
            icon: Icons.lock_outline,
            text: '备份在手机上就已经加密了，图床和服务器都看不到你的数据。'
                '分享码只是「链接清单」，谁拿到也解不开。',
          ),
          const SizedBox(height: 14),
          if (_created != null)
            _resultCard(scheme)
          else ...<Widget>[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _useSaved,
              onChanged: _busy ? null : (v) => setState(() => _useSaved = v),
              title: const Text('用已设置的备份密码加密',
                  style: TextStyle(fontSize: 13.5)),
              subtitle: Text(
                _useSaved
                    ? '恢复时输入你设置的那个备份密码即可'
                    : '没设置过备份密码？在这里临时输一个',
                style: const TextStyle(fontSize: 10.5),
              ),
            ),
            if (!_useSaved) ...<Widget>[
              const SizedBox(height: 4),
              TextField(
                controller: _pwCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '设置一个密码（至少 6 位）',
                  helperText: '恢复时必须输同一个密码，忘了就打不开',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                hintText: '例如：11 月全部数据',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 16),
            if (_busy) ...<Widget>[
              LinearProgressIndicator(value: _progress, minHeight: 6),
              const SizedBox(height: 8),
              Text(_stage, style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
            ],
            if (_error != null) ...<Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withAlpha(120),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(_error!,
                    style: TextStyle(fontSize: 12, color: scheme.error)),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: _busy ? null : _create,
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text(_busy ? '处理中…' : '打包并生成分享码'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '大文件会自动切成多块分别上传（单块 15MB），分享码会记录块数和原始大小，'
              '新设备只需输入分享码就能还原。',
              style: TextStyle(fontSize: 10.5, height: 1.55, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _resultCard(ColorScheme scheme) {
    final c = _created!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: scheme.primary.withAlpha(12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.primary.withAlpha(50)),
          ),
          child: Column(
            children: <Widget>[
              Icon(Icons.check_circle, size: 32, color: scheme.primary),
              const SizedBox(height: 8),
              Text('分享码已生成',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary)),
              const SizedBox(height: 12),
              SelectableText(
                c.code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.2,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${_mb(c.size)} · ${c.partCount} 块'
                '${c.expiresAt == null ? '' : ' · ${Fmt.date(c.expiresAt!)} 前有效'}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: c.code));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制分享码')),
                  );
                },
                icon: const Icon(Icons.copy, size: 17),
                label: const Text('复制分享码'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.done, size: 17),
                label: const Text('完成'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ShareInfoBanner(
          icon: Icons.info_outline,
          text: '在新手机上：设置 → 分享码 → 导入，输入这串码，'
              '再输入你设置备份时的密码，就能完整还原。\n'
              '分享码默认 30 天有效；随时可以在这里重新生成。',
        ),
      ],
    );
  }

  String _mb(int b) => '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// Uint8List 的别名（避免和 web 编译时的类型推断打架）
typedef Uint8ListLike = Uint8List;
