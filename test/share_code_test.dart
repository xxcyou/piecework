import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/services/share_code_service.dart';
import 'package:piecework/ui/widgets/share_widgets.dart';

/// 分享码：清单解析 / 分片 / 大小校验
void main() {
  test('清单解析：分片按 n 排序，split 判断正确', () {
    final m = ShareManifest.fromJson('AB12-CD34-EF56-GH78', <String, dynamic>{
      'v': 1,
      'size': 300,
      'parts': <dynamic>[
        <String, dynamic>{'n': 2, 'url': 'https://taimg.y4cc.cc/file/b', 'size': 100},
        <String, dynamic>{'n': 1, 'url': 'https://taimg.y4cc.cc/file/a', 'size': 200},
      ],
      'createdAt': 1700000000000,
      'expiresAt': 1800000000000,
    });
    expect(m, isNotNull);
    expect(m!.split, isTrue);
    expect(m.parts.first.n, 1);
    expect(m.parts.first.url, endsWith('/a'));
    expect(m.size, 300);
  });

  test('单分片不算 split', () {
    final m = ShareManifest.fromJson('C', <String, dynamic>{
      'size': 10,
      'parts': <dynamic>[
        <String, dynamic>{'n': 1, 'url': 'https://taimg.y4cc.cc/file/x', 'size': 10},
      ],
    });
    expect(m!.split, isFalse);
  });

  test('没有分片 → 解析失败（不会当成空备份）', () {
    expect(ShareManifest.fromJson('C', <String, dynamic>{'parts': <dynamic>[]}), isNull);
    expect(ShareManifest.fromJson('C', null), isNull);
  });

  test('坏分片（没 url）被跳过', () {
    final m = ShareManifest.fromJson('C', <String, dynamic>{
      'parts': <dynamic>[
        <String, dynamic>{'n': 1, 'size': 5},
        <String, dynamic>{'n': 2, 'url': 'https://taimg.y4cc.cc/file/ok', 'size': 5},
      ],
    });
    expect(m!.parts.length, 1);
  });

  group('分享码输入辅助', () {
    test('自动大写 + 每 4 位加横杠', () {
      expect(formatShareCode('ab12cd34ef56gh78'), 'AB12-CD34-EF56-GH78');
    });
    test('粘贴带空格/小写也能整理', () {
      expect(formatShareCode('  3q5t mbfh bmbm 2pmp '), '3Q5T-MBFH-BMBM-2PMP');
    });
    test('超过 16 位被截断', () {
      expect(formatShareCode('A' * 30), 'AAAA-AAAA-AAAA-AAAA');
    });
    test('边输边分组（4/8/12 位）', () {
      expect(formatShareCode('AB'), 'AB');
      expect(formatShareCode('ABCD'), 'ABCD');
      expect(formatShareCode('ABCDE'), 'ABCD-E');
      expect(formatShareCode('ABCDEFGH'), 'ABCD-EFGH');
    });
  });

  test('图床返回解析：Sanyue ImgHub 的 [{src}] 格式', () {
    expect(
      ShareCodeService.parseUploadedUrl('[{"src":"/file/1796148768112_t.bin"}]'),
      '/file/1796148768112_t.bin',
    );
  });

  test('图床返回解析：纯文本 URL / 嵌套 data.url', () {
    expect(ShareCodeService.parseUploadedUrl('https://x/y.bin'), 'https://x/y.bin');
    expect(
      ShareCodeService.parseUploadedUrl('{"data":{"url":"https://a/b.bin"}}'),
      'https://a/b.bin',
    );
    expect(ShareCodeService.parseUploadedUrl('{"code":500}'), isNull);
    expect(ShareCodeService.parseUploadedUrl('not json'), isNull);
  });

  test('SharePart 往返 JSON 保留 sha256', () {
    const p = SharePart(n: 1, url: 'https://a/b', size: 9, sha256: 'abc');
    final j = p.toJson();
    final back = SharePart.fromJson(j)!;
    expect(back.sha256, 'abc');
    expect(back.size, 9);
  });
}
