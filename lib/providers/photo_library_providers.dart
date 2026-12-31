import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/piece_record.dart';
import '../data/services/photo_index_service.dart';
import '../data/services/photo_service.dart';
import 'db_providers.dart';
import 'records_providers.dart';

/// 相册里的一张「已经用过的图」
class PhotoLibraryEntry {
  const PhotoLibraryEntry({
    required this.name,
    required this.styleModel,
    required this.color,
    required this.size,
    required this.at,
    required this.refs,
    required this.number,
  });

  final String name;

  /// 这张图第一次被哪条记录用上（用来在列表里标注「A1023 · M」）
  final String styleModel;
  final String color;
  final String size;
  final DateTime at;

  /// 有多少条记录在引用它（内容寻址，同一张图只存一份）
  final int refs;

  /// 图库编号（#12 里的 12），AI 可以用它精确引用这张图
  final int number;

  String get id => '#$number';

  String get label {
    final parts = <String>[
      if (styleModel.isNotEmpty) styleModel else '未填型号',
      if (color.isNotEmpty) color,
      if (size.isNotEmpty) size,
    ];
    return parts.join(' · ');
  }
}

/// 相册：本机所有**记录用过的照片**，按时间倒序。
///
/// 为什么要它：新建一条记录时，如果这个型号以前拍过图，没必要重拍/重传 ——
/// 直接引用同一份文件就行（图片是内容寻址的，多引用一份不占额外空间）。
final photoLibraryProvider = FutureProvider<List<PhotoLibraryEntry>>((ref) async {
  final records = ref.watch(recordsProvider).valueOrNull ?? const <PieceRecord>[];
  final gc = ref.read(photoGcProvider);

  final counts = await gc.refCounts();
  final newest = <String, PhotoLibraryEntry>{};

  for (final r in records) {
    final name = r.photoName;
    if (name.isEmpty) continue;
    final old = newest[name];
    if (old == null || r.createdAt.isAfter(old.at)) {
      newest[name] = PhotoLibraryEntry(
        name: name,
        styleModel: r.styleModel,
        color: r.color,
        size: r.size,
        at: r.createdAt,
        refs: counts[name] ?? 0,
        number: 0, // 下面统一分配
      );
    }
  }

  // 只保留文件真的还在的（记录可能引用着一张早被删掉的图）
  final alive = <PhotoLibraryEntry>[];
  for (final e in newest.values) {
    if (await PhotoService.instance.fileOf(e.name) != null) alive.add(e);
  }
  // 编号按「最早出现」的顺序分配，跟拍摄顺序一致；分配后不再变
  alive.sort((a, b) => a.at.compareTo(b.at));
  await PhotoIndexService.instance.ensure(alive.map((e) => e.name).toList());

  final out = <PhotoLibraryEntry>[
    for (final e in alive)
      PhotoLibraryEntry(
        name: e.name,
        styleModel: e.styleModel,
        color: e.color,
        size: e.size,
        at: e.at,
        refs: e.refs,
        number: PhotoIndexService.instance.numberOf(e.name) ?? 0,
      ),
  ];
  out.sort((a, b) => b.at.compareTo(a.at));
  return out;
});
