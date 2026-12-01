import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../core/app_info.dart';

/// 分享码里的一个分片
class SharePart {
  const SharePart({
    required this.n,
    required this.url,
    required this.size,
    this.sha256 = '',
  });

  final int n;
  final String url;
  final int size;
  final String sha256;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'url': url,
        'size': size,
        if (sha256.isNotEmpty) 'sha256': sha256,
      };

  static SharePart? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = raw.map((k, v) => MapEntry('$k', v));
    final url = (m['url'] as String?) ?? '';
    if (url.isEmpty) return null;
    return SharePart(
      n: (m['n'] as num?)?.toInt() ?? 0,
      url: url,
      size: (m['size'] as num?)?.toInt() ?? 0,
      sha256: (m['sha256'] as String?) ?? '',
    );
  }
}

/// 从分享码查回来的备份清单
class ShareManifest {
  const ShareManifest({
    required this.code,
    required this.size,
    required this.parts,
    required this.createdAt,
    required this.expiresAt,
    this.note = '',
  });

  final String code;
  final int size;
  final List<SharePart> parts;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String note;

  bool get split => parts.length > 1;

  static ShareManifest? fromJson(String code, Object? raw) {
    if (raw is! Map) return null;
    final m = raw.map((k, v) => MapEntry('$k', v));
    final parts = <SharePart>[];
    for (final p in (m['parts'] as List?) ?? const <dynamic>[]) {
      final sp = SharePart.fromJson(p);
      if (sp != null) parts.add(sp);
    }
    if (parts.isEmpty) return null;
    parts.sort((a, b) => a.n.compareTo(b.n));
    return ShareManifest(
      code: code,
      size: (m['size'] as num?)?.toInt() ?? parts.fold(0, (a, p) => a + p.size),
      parts: parts,
      createdAt: DateTime.tryParse(
          DateTime.fromMillisecondsSinceEpoch(
                  (m['createdAt'] as num?)?.toInt() ?? 0)
              .toIso8601String()),
      expiresAt: (m['expiresAt'] as num?) == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (m['expiresAt'] as num).toInt()),
      note: (m['note'] as String?) ?? '',
    );
  }
}

/// 创建分享码的结果
class ShareCreated {
  const ShareCreated({
    required this.code,
    required this.deleteToken,
    required this.size,
    required this.partCount,
    this.expiresAt,
  });

  final String code;
  final String deleteToken;
  final int size;
  final int partCount;
  final DateTime? expiresAt;
}

/// 进度回调（0..1，阶段说明）
typedef ShareStage = void Function(double? progress, String stage);

/// 分享码：把加密备份切成 ≤15MB 分片传到图床，再用 Cloudflare 服务换分享码。
///
/// **上传的是已经加密的字节**，服务端和图床都看不到明文。
class ShareCodeService {
  ShareCodeService._();

  static final ShareCodeService instance = ShareCodeService._();

  // ───────────────── 创建 ─────────────────

  Future<ShareCreated> create(
    Uint8List encryptedBlob, {
    String note = '',
    int expiresDays = 30,
    ShareStage? onStage,
  }) async {
    if (encryptedBlob.isEmpty) {
      throw const FormatException('备份内容是空的');
    }

    // 1) 切块
    final parts = <Uint8List>[];
    for (var i = 0; i < encryptedBlob.length; i += kShareChunkBytes) {
      final end = (i + kShareChunkBytes < encryptedBlob.length)
          ? i + kShareChunkBytes
          : encryptedBlob.length;
      parts.add(Uint8List.sublistView(encryptedBlob, i, end));
    }

    // 2) 逐块上传图床
    final uploaded = <SharePart>[];
    for (var i = 0; i < parts.length; i++) {
      final chunk = parts[i];
      onStage?.call(
        parts.length == 1 ? null : i / parts.length,
        '上传第 ${i + 1}/${parts.length} 块（${_mb(chunk.length)}）',
      );
      final url = await _uploadChunk(chunk, index: i + 1);
      uploaded.add(
        SharePart(
          n: i + 1,
          url: url,
          size: chunk.length,
          sha256: sha256.convert(chunk).toString(),
        ),
      );
    }

    // 3) 换分享码
    onStage?.call(1, '生成分享码…');
    final created = await _register(
      size: encryptedBlob.length,
      parts: uploaded,
      note: note,
      expiresDays: expiresDays,
    );
    return created;
  }

  Future<String> _uploadChunk(Uint8List chunk, {required int index}) async {
    final req = http.MultipartRequest('POST', Uri.parse(kTaimgUploadUrl));
    req.files.add(http.MultipartFile.fromBytes('file', chunk, filename: 'pw_$index.bin'));
    final streamed = await req.send().timeout(const Duration(minutes: 3));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200 && streamed.statusCode != 201) {
      throw FormatException('图床上传失败（HTTP ${streamed.statusCode}）');
    }
    final path = parseUploadedUrl(body);
    if (path == null) {
      throw FormatException('图床返回看不懂：${body.length > 120 ? body.substring(0, 120) : body}');
    }
    final full = path.startsWith('http') ? path : '$kTaimgFileBase$path';
    return full;
  }

  /// 兼容几种常见返回：`[{"src":"/file/x"}]`、`{"data":{"url":"…"}}` 等
  ///
  /// 图床返回格式各家用得都不一样，这里做宽松解析：
  /// * 纯文本 URL
  /// * JSON 里任意层级的 src / url / link / path / file
  static String? parseUploadedUrl(String body) {
    final t = body.trim();
    if (t.startsWith('http')) return t;
    try {
      return _dig(jsonDecode(t));
    } catch (_) {
      return null;
    }
  }

  static String? _dig(Object? v) {
    if (v is String && v.isNotEmpty) {
      if (v.startsWith('http') || v.startsWith('/')) return v;
      return null;
    }
    if (v is List) {
      for (final e in v) {
        final r = _dig(e);
        if (r != null) return r;
      }
      return null;
    }
    if (v is Map) {
      for (final key in <String>['src', 'url', 'link', 'path', 'file']) {
        final r = _dig(v[key]);
        if (r != null) return r;
      }
      for (final e in v.values) {
        final r = _dig(e);
        if (r != null) return r;
      }
    }
    return null;
  }

  Future<ShareCreated> _register({
    required int size,
    required List<SharePart> parts,
    required String note,
    required int expiresDays,
  }) async {
    final body = jsonEncode(<String, dynamic>{
      'v': 1,
      'size': size,
      'expiresDays': expiresDays,
      if (note.trim().isNotEmpty) 'note': note.trim(),
      'parts': parts.map((p) => p.toJson()).toList(),
    });

    final headers = <String, String>{'Content-Type': 'application/json'};
    // 配了密钥就签名（X-Ts 与请求体一起签，5 分钟窗口防重放）
    if (kShareApiHmacSecret.isNotEmpty) {
      final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
      headers['X-Ts'] = ts;
      headers['X-Sig'] = _hmac('$ts\n$body');
    }

    final res = await http
        .post(Uri.parse('$kShareApiBase/v1/share'), headers: headers, body: body)
        .timeout(const Duration(seconds: 30));
    final map = _asMap(res.body);
    if (res.statusCode != 200 || map == null || map['ok'] != true) {
      throw FormatException(_err(map, res.statusCode));
    }
    return ShareCreated(
      code: '${map['code'] ?? ''}',
      deleteToken: '${map['deleteToken'] ?? ''}',
      size: (map['size'] as num?)?.toInt() ?? size,
      partCount: (map['partCount'] as num?)?.toInt() ?? parts.length,
      expiresAt: (map['expiresAt'] as num?) == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((map['expiresAt'] as num).toInt()),
    );
  }

  // ───────────────── 查询 / 下载 ─────────────────

  Future<ShareManifest> fetch(String code) async {
    final norm = code.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
    if (norm.length != 16) {
      throw const FormatException('分享码应该是 16 位，检查一下');
    }
    final res = await http
        .get(Uri.parse('$kShareApiBase/v1/share/$norm'))
        .timeout(const Duration(seconds: 20));
    final map = _asMap(res.body);
    if (res.statusCode != 200 || map == null || map['ok'] != true) {
      throw FormatException(_err(map, res.statusCode));
    }
    final m = ShareManifest.fromJson(code, map);
    if (m == null) throw const FormatException('分享码内容不完整');
    return m;
  }

  /// 下载所有分片并合并；返回原始（仍加密的）字节
  Future<Uint8List> downloadAndMerge(
    ShareManifest manifest, {
    ShareStage? onStage,
  }) async {
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < manifest.parts.length; i++) {
      final p = manifest.parts[i];
      onStage?.call(
        manifest.parts.length == 1 ? null : i / manifest.parts.length,
        '下载第 ${i + 1}/${manifest.parts.length} 块（${_mb(p.size)}）',
      );
      final bytes = await _downloadPart(p.url);
      if (p.size > 0 && bytes.length != p.size) {
        throw FormatException('第 ${i + 1} 块大小不对（${bytes.length} / ${p.size}）');
      }
      if (p.sha256.isNotEmpty && sha256.convert(bytes).toString() != p.sha256) {
        throw FormatException('第 ${i + 1} 块校验失败（文件被改过或没下全）');
      }
      out.add(bytes);
    }
    final merged = out.takeBytes();
    if (manifest.size > 0 && merged.length != manifest.size) {
      throw FormatException('合并后大小不对（${merged.length} / ${manifest.size}）');
    }
    onStage?.call(1, '合并完成');
    return merged;
  }

  Future<Uint8List> _downloadPart(String url) async {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 3));
    if (res.statusCode != 200) {
      throw FormatException('下载失败（HTTP ${res.statusCode}）：$url');
    }
    return res.bodyBytes;
  }

  /// 删除一个分享码（需要 create 时返回的 token）
  Future<bool> deleteRemote(String code, String deleteToken) async {
    final norm = code.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
    try {
      final res = await http.delete(
        Uri.parse('$kShareApiBase/v1/share/$norm'),
        headers: <String, String>{'X-Delete-Token': deleteToken},
      ).timeout(const Duration(seconds: 20));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ───────────────── 工具 ─────────────────

  String _hmac(String text) {
    final h = Hmac(sha256, utf8.encode(kShareApiHmacSecret));
    return h.convert(utf8.encode(text)).toString();
  }

  Map<String, dynamic>? _asMap(String body) {
    try {
      final v = jsonDecode(body);
      if (v is Map) return v.map((k, val) => MapEntry('$k', val));
    } catch (_) {}
    return null;
  }

  String _err(Map<String, dynamic>? map, int status) {
    final e = map?['error']?.toString() ?? '';
    return switch (e) {
      'rate_limited' => '操作太频繁了，过一会儿再试',
      'not_found' => '分享码不存在（或已过期）',
      'expired' => '这个分享码已经过期了',
      'bad_code' => '分享码格式不对',
      'bad_part_url' => '分片链接不被服务端接受',
      'body_too_large' => '分片信息太大',
      'bad_signature' => '服务端签名校验失败（App 密钥和服务端不一致）',
      _ => '服务端返回错误（HTTP $status${e.isEmpty ? '' : ' · $e'}）',
    };
  }

  String _mb(int bytes) => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
