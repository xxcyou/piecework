import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/services/share_history.dart';

/// 分享码历史（本地记录，不进备份）
void main() {
  test('序列化往返：码/大小/分片/备注/令牌/类型', () {
    final item = ShareHistoryItem(
      code: 'AB12-CD34-EF56-GH78',
      createdAt: DateTime(2026, 12, 2, 13, 20),
      size: 31457280,
      partCount: 2,
      note: '11 月全部',
      expiresAt: DateTime(2027, 1, 1),
      deleteToken: 'tok',
      kind: 'created',
    );
    final back = ShareHistoryItem.fromJson(item.toJson())!;
    expect(back.code, 'AB12-CD34-EF56-GH78');
    expect(back.size, 31457280);
    expect(back.partCount, 2);
    expect(back.note, '11 月全部');
    expect(back.deleteToken, 'tok');
    expect(back.kind, 'created');
  });

  test('缺码的记录直接丢弃（坏数据不 panic）', () {
    expect(ShareHistoryItem.fromJson(<String, dynamic>{'size': 1}), isNull);
    expect(ShareHistoryItem.fromJson(null), isNull);
  });

  test('过期判断', () {
    final old = ShareHistoryItem(
      code: 'X',
      createdAt: DateTime(2020),
      size: 1,
      partCount: 1,
      expiresAt: DateTime(2020, 1, 2),
    );
    expect(old.expired, isTrue);

    final live = ShareHistoryItem(
      code: 'Y',
      createdAt: DateTime.now(),
      size: 1,
      partCount: 1,
      expiresAt: DateTime.now().add(const Duration(days: 10)),
    );
    expect(live.expired, isFalse);
  });

  test('没有有效期不算过期', () {
    final i = ShareHistoryItem(
      code: 'Z',
      createdAt: DateTime.now(),
      size: 1,
      partCount: 1,
    );
    expect(i.expired, isFalse);
  });

  test('导入过的记录带 imported 标记', () {
    final i = ShareHistoryItem(
      code: 'Q',
      createdAt: DateTime.now(),
      size: 1,
      partCount: 1,
      kind: 'imported',
    );
    final back = ShareHistoryItem.fromJson(i.toJson())!;
    expect(back.kind, 'imported');
  });
}
