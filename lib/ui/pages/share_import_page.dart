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
import '../../providers/chat_providers.dart';
import '../../providers/records_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/profile_providers.dart';
import '../../providers/presets_providers.dart';
import '../widgets/share_widgets.dart';

/// 导入分享码：查清单 → 下载合并 → 输入密码 → 还原
class ShareImportPage extends ConsumerStatefulWidget {
  const ShareImportPage({super.key});

  @override
  ConsumerState<ShareImportPage> createState() => _ShareImportPageState();
}

class _ShareImportPageState extends ConsumerState<ShareImportPage> {
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _pwCtrl = TextEditingController();

  bool _busy = false;
  String _stage = '';
  double? _progress;
  String? _error;

  ShareManifest? _manifest;
  Uint8List? _merged;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  /// ① 查分享码
  Future<void> _lookup() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _stage = '查询分享码…';
      _progress = null;
      _manifest = null;
      _merged = null;
    });
    try {
      final m = await ShareCodeService.instance.fetch(code);
      // 记录到本地历史
      await ShareHistoryService.instance.add(ShareHistoryItem(
        code: m.code,
        createdAt: DateTime.now(),
        size: m.size,
        partCount: m.parts.length,
        note: m.note,
        expiresAt: m.expiresAt,
        kind: 'imported',
      ));
      if (!mounted) return;
      setState(() {
        _manifest = m;
        _busy = false;
        _stage = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
        _stage = '';
      });
    }
  }

  /// ② 下载 + 合并
  Future<void> _download() async {
    final m = _manifest;
    if (m == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
      _stage = '下载中…';
    });
    try {
      final bytes = await ShareCodeService.instance.downloadAndMerge(
        m,
        onStage: (p, stage) {
          if (!mounted) return;
          setState(() {
            _progress = p;
            _stage = stage;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _merged = bytes;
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

  /// ③ 输密码还原
  Future<void> _restore() async {
    final bytes = _merged;
    if (bytes == null) return;
    final pw = _pwCtrl.text.trim();
    if (pw.isEmpty) {
      setState(() => _error = '请输入备份密码');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认还原？'),
        content: const Text(
          '会用分享码里的数据覆盖本机现有数据。\n建议先在本机做一次备份。',
          style: TextStyle(fontSize: 12.5, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('还原'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
      _stage = '解密并还原…';
    });
    try {
      // PBKDF2 + AES 很吃 CPU，放后台线程（否则点「还原」要卡好几秒）
      final zip = await decryptInBackground(bytes, pw);
      final report =
          await BackupService(ref.read(isarProvider)).restore(zip);
      // 恢复后把所有相关状态刷新一遍（身份卡/会话/预设/设置）
      ref.invalidate(recordsProvider);
      ref.invalidate(presetsProvider);
      ref.invalidate(settingsProvider);
      ref.invalidate(chatProvider);
      ref.invalidate(profilesProvider);
      ref.invalidate(sessionsProvider);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = '';
      });
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('还原完成'),
          content: Text('${report.summary}\n\n现在可以正常使用了。',
              style: const TextStyle(fontSize: 12.5, height: 1.6)),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('好'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = '';
        _error = e is FormatException
            ? '解密失败：密码不对，或数据不完整'
            : '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = _manifest;
    return Scaffold(
      appBar: AppBar(title: const Text('导入分享码')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          ShareInfoBanner(
            icon: Icons.info_outline,
            text: '输入对方给你的分享码，App 会自己找到备份分片、下载合并，'
                '最后再输一次备份密码就能还原。',
          ),
          const SizedBox(height: 14),

          TextField(
            controller: _codeCtrl,
            enabled: m == null && !_busy,
            keyboardType: TextInputType.visiblePassword,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: const <TextInputFormatter>[ShareCodeFormatter()],
            style: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 2),
            decoration: InputDecoration(
              labelText: '分享码',
              hintText: 'XXXX-XXXX-XXXX-XXXX',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: '粘贴',
                icon: const Icon(Icons.paste, size: 18),
                onPressed: m != null || _busy
                    ? null
                    : () async {
                        final d = await Clipboard.getData(Clipboard.kTextPlain);
                        if (d?.text != null) {
                          _codeCtrl.text = d!.text!.trim();
                          await _lookup();
                        }
                      },
              ),
            ),
            onChanged: (v) {
              // 输满 16 位就自动查询，省得再点一下
              final n = v.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
              if (n.length == 16 && !_busy && _manifest == null) _lookup();
            },
            onSubmitted: (_) => _lookup(),
          ),
          const SizedBox(height: 12),

          if (_busy) ...<Widget>[
            LinearProgressIndicator(value: _progress, minHeight: 6),
            const SizedBox(height: 8),
            Text(_stage,
                style: TextStyle(
                    fontSize: 11.5, color: scheme.onSurfaceVariant)),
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

          // ① 查询
          if (m == null)
            FilledButton.icon(
              onPressed: _busy ? null : _lookup,
              icon: const Icon(Icons.search, size: 18),
              label: Text(_busy ? '查询中…' : '查询分享码'),
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13)),
            ),

          // ② 清单信息
          if (m != null) ...<Widget>[
            _manifestCard(scheme, m),
            const SizedBox(height: 12),
            if (_merged == null)
              FilledButton.icon(
                onPressed: _busy ? null : _download,
                icon: const Icon(Icons.download, size: 18),
                label: Text(_busy
                    ? '下载中…'
                    : (m.split ? '下载并合并 ${m.parts.length} 个分片' : '下载备份')),
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13)),
              )
            else ...<Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E9F6E).withAlpha(16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.check_circle,
                        size: 16, color: Color(0xFF0E9F6E)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '已下载并合并（${(m.size / 1024 / 1024).toStringAsFixed(1)} MB），'
                        '现在输入备份密码还原',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pwCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '备份密码',
                  hintText: '生成分享码时设置的那个密码',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _restore,
                icon: const Icon(Icons.restore, size: 18),
                label: Text(_busy ? '还原中…' : '解密并还原'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  backgroundColor: scheme.primary,
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() {
                  _manifest = null;
                  _merged = null;
                  _pwCtrl.clear();
                  _codeCtrl.clear();
                }),
                child: const Text('重新输入分享码', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _manifestCard(ColorScheme scheme, ShareManifest m) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withAlpha(60),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withAlpha(120)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.inventory_2_outlined,
                  size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              const Text('找到备份',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primary.withAlpha(18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  m.split ? '分 ${m.parts.length} 块' : '单文件',
                  style: TextStyle(fontSize: 9.5, color: scheme.primary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _row('原始大小', '${(m.size / 1024 / 1024).toStringAsFixed(2)} MB'),
          _row('分片数量', '${m.parts.length}'),
          if (m.createdAt != null)
            _row('创建时间', Fmt.dateTime(m.createdAt!)),
          if (m.expiresAt != null)
            _row('有效期至', Fmt.date(m.expiresAt!)),
          if (m.note.isNotEmpty) _row('备注', m.note),
          const SizedBox(height: 6),
          Text(
            '备份是加密的，下载后需要输入生成时的密码。',
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 68,
              child: Text(k,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF8B93A1))),
            ),
            Expanded(
              child: Text(v, style: const TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      );
}
