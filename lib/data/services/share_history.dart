import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 一条分享码历史（仅本机保存，不进备份）
class ShareHistoryItem {
  ShareHistoryItem({
    required this.code,
    required this.createdAt,
    required this.size,
    required this.partCount,
    this.note = '',
    this.expiresAt,
    this.deleteToken = '',
    this.kind = 'created',
  });

  final String code;
  final DateTime createdAt;
  final int size;
  final int partCount;
  final String note;
  final DateTime? expiresAt;

  /// 创建时服务端返回的删除令牌（用于「删除分享码」）
  final String deleteToken;

  /// created = 我生成的；imported = 我导入过的
  final String kind;

  bool get expired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'code': code,
        'createdAt': createdAt.toIso8601String(),
        'size': size,
        'partCount': partCount,
        'note': note,
        'expiresAt': expiresAt?.toIso8601String(),
        'deleteToken': deleteToken,
        'kind': kind,
      };

  static ShareHistoryItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = raw.map((k, v) => MapEntry('$k', v));
    final code = (m['code'] as String?) ?? '';
    if (code.isEmpty) return null;
    return ShareHistoryItem(
      code: code,
      createdAt: DateTime.tryParse((m['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      size: (m['size'] as num?)?.toInt() ?? 0,
      partCount: (m['partCount'] as num?)?.toInt() ?? 0,
      note: (m['note'] as String?) ?? '',
      expiresAt: DateTime.tryParse((m['expiresAt'] as String?) ?? ''),
      deleteToken: (m['deleteToken'] as String?) ?? '',
      kind: (m['kind'] as String?) ?? 'created',
    );
  }
}

/// 分享码历史：纯本地 JSON 文件（不写数据库 → 自然不进备份）
class ShareHistoryService {
  ShareHistoryService._();

  static final ShareHistoryService instance = ShareHistoryService._();

  /// 最多留多少条
  static const int keep = 50;

  File? _file;

  Future<File> _f() async {
    if (_file != null) return _file!;
    final docs = await getApplicationDocumentsDirectory();
    return _file = File(p.join(docs.path, 'share_code_history.json'));
  }

  Future<List<ShareHistoryItem>> load() async {
    try {
      final f = await _f();
      if (!await f.exists()) return <ShareHistoryItem>[];
      final v = jsonDecode(await f.readAsString());
      if (v is! List) return <ShareHistoryItem>[];
      final out = <ShareHistoryItem>[];
      for (final e in v) {
        final i = ShareHistoryItem.fromJson(e);
        if (i != null) out.add(i);
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (_) {
      return <ShareHistoryItem>[];
    }
  }

  Future<void> _save(List<ShareHistoryItem> list) async {
    try {
      final f = await _f();
      await f.writeAsString(
        jsonEncode(list.map((e) => e.toJson()).toList()),
        flush: true,
      );
    } catch (_) {}
  }

  /// 加一条（同码覆盖，最多保留 [keep] 条）
  Future<void> add(ShareHistoryItem item) async {
    final list = await load();
    list.removeWhere((e) => e.code.replaceAll('-', '') ==
        item.code.replaceAll('-', ''));
    list.insert(0, item);
    await _save(list.take(keep).toList());
  }

  Future<void> remove(String code) async {
    final norm = code.replaceAll('-', '').toUpperCase();
    final list = await load();
    list.removeWhere((e) => e.code.replaceAll('-', '').toUpperCase() == norm);
    await _save(list);
  }

  Future<void> clear() async => _save(<ShareHistoryItem>[]);
}
