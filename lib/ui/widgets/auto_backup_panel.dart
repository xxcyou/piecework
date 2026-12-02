import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device_backup_card.dart';
import 'secure_backup_card.dart';

/// 「自动备份」统一面板
///
/// 以前是两个卡片（免设置备份 / 加密备份），用户会以为是两件事。
/// 合并成一块，讲清楚：**两种落点，同一套自动备份**。
class AutoBackupPanel extends ConsumerWidget {
  const AutoBackupPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1B1E24) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withAlpha(140)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.shield_outlined, size: 17, color: scheme.primary),
              const SizedBox(width: 7),
              Text('自动备份',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primary.withAlpha(18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('始终开启',
                    style: TextStyle(fontSize: 9.5, color: scheme.primary)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '数据一改就自动备份。下面两种落点可以只用一种，也可以都开。',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),

          // ① 免设置：写到「下载/Piecework」
          const DeviceBackupCard(embedded: true),

          const SizedBox(height: 6),
          _label(scheme, '自定义文件夹加密备份（可选，推荐）',
              '选一个文件夹 + 设密码，多一层保险，也能配合分享码跨设备恢复'),
          const SizedBox(height: 6),

          // ② 自定义文件夹
          const SecureBackupSection(),
        ],
      ),
    );
  }

  Widget _label(ColorScheme scheme, String title, String sub) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.folder_outlined, size: 14, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Text(sub,
                style: TextStyle(
                    fontSize: 10, color: scheme.onSurfaceVariant)),
          ),
        ],
      );
}
