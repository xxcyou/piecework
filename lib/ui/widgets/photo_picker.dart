import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/photo_library_providers.dart';
import 'photo_thumb.dart';

/// 打开「选一张已有的图」面板；返回选中的文件名（取消返回 null）
Future<String?> pickExistingPhoto(
  BuildContext context,
  WidgetRef ref, {
  String preferStyleModel = '',
}) async {
  final entries = await ref.read(photoLibraryProvider.future);
  if (!context.mounted) return null;
  if (entries.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('还没有任何照片：先随便给一条记录拍一张，之后就能复用')),
    );
    return null;
  }

  final preferred = preferStyleModel.trim();
  final same = preferred.isEmpty
      ? const <PhotoLibraryEntry>[]
      : entries.where((e) => e.styleModel == preferred).toList();
  final others = entries.where((e) => !same.contains(e)).toList();

  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      Widget grid(List<PhotoLibraryEntry> list) => GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.72,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final e = list[i];
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.of(ctx).pop(e.name),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    PhotoThumb(name: e.name, size: 64, radius: 10),
                    const SizedBox(height: 3),
                    Text(
                      e.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9.5, height: 1.2),
                    ),
                    Text(
                      e.refs > 1 ? '被 ${e.refs} 条引用' : '1 条记录在用',
                      style: TextStyle(
                        fontSize: 8.5,
                        height: 1.2,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            },
          );

      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        maxChildSize: 0.92,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.photo_library_outlined,
                    size: 17, color: scheme.primary),
                const SizedBox(width: 6),
                const Text(
                  '选一张已有的图',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '共 ${entries.length} 张',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '同一张图只存一份，多条记录共用不占额外空间；删记录也不会把图删掉。',
              style: TextStyle(
                fontSize: 10.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (same.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                '同型号（$preferred）',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              grid(same),
            ],
            if (others.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                same.isEmpty ? '全部照片' : '其他照片',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              grid(others),
            ],
          ],
        ),
      );
    },
  );
}
