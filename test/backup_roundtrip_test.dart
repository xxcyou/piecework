import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/models/app_setting.dart';
import 'package:piecework/data/models/chat_session.dart';
import 'package:piecework/data/models/filter_preset.dart';
import 'package:piecework/data/models/piece_record.dart';
import 'package:piecework/data/services/backup_service.dart';

/// 备份必须「原样还原」：身份归属、设置、会话都不能丢/合并
void main() {
  test('记录的身份归属不能丢（以前漏了 → 还原后全落到默认身份）', () {
    final r = PieceRecord()
      ..id = 12
      ..profileId = 7
      ..styleModel = 'A1'
      ..color = '黑'
      ..size = 'M'
      ..unit = '件'
      ..quantity = 300
      ..unitPrice = 0.45
      ..note = '备注'
      ..photoName = ''
      ..createdAt = DateTime(2026, 11, 20);
    final back = BackupCodecTestApi.recordFromJson(
      BackupCodecTestApi.recordToJson(r),
    );
    expect(back.profileId, 7);
    expect(back.quantity, 300);
    expect(back.styleModel, 'A1');
  });

  test('不同身份的记录还原后仍然各自归属，不会合并', () {
    final a = PieceRecord()
      ..profileId = 1
      ..styleModel = 'A'
      ..unit = '件'
      ..quantity = 1
      ..unitPrice = 1
      ..color = ''
      ..size = ''
      ..note = ''
      ..photoName = ''
      ..createdAt = DateTime(2026);
    final b = PieceRecord()
      ..profileId = 7
      ..styleModel = 'B'
      ..unit = '件'
      ..quantity = 2
      ..unitPrice = 1
      ..color = ''
      ..size = ''
      ..note = ''
      ..photoName = ''
      ..createdAt = DateTime(2026);
    final ra = BackupCodecTestApi.recordFromJson(
        BackupCodecTestApi.recordToJson(a));
    final rb = BackupCodecTestApi.recordFromJson(
        BackupCodecTestApi.recordToJson(b));
    expect(ra.profileId, 1);
    expect(rb.profileId, 7);
  });

  test('设置要备份：工作模式 / 许可码 / WebDAV / 当前身份', () {
    final s = AppSetting()
      ..workMode = 1
      ..activeProfileId = 9
      ..aiLicenseCode = 'LIC-123'
      ..webdavUrl = 'https://dav.example.com/x'
      ..webdavUser = 'u'
      ..webdavPass = 'p'
      ..webdavEnabled = true
      ..reportTitle = '我的报表';
    final back = BackupCodecTestApi.settingFromJson(
      BackupCodecTestApi.settingToJson(s),
    );
    expect(back.workMode, 1);
    expect(back.activeProfileId, 9);
    expect(back.aiLicenseCode, 'LIC-123');
    expect(back.webdavUrl, 'https://dav.example.com/x');
    expect(back.webdavEnabled, isTrue);
    expect(back.reportTitle, '我的报表');
  });

  test('会话要备份（否则还原后对话列表是空的）', () {
    final s = ChatSession()
      ..id = 5
      ..profileId = 7
      ..title = '张三的对话'
      ..createdAt = DateTime(2026, 11, 1)
      ..updatedAt = DateTime(2026, 11, 2)
      ..messageCount = 3;
    final back = BackupCodecTestApi.sessionFromJson(
      BackupCodecTestApi.sessionToJson(s),
    );
    expect(back.profileId, 7);
    expect(back.title, '张三的对话');
    expect(back.messageCount, 3);
  });

  test('筛选预设也带身份', () {
    final p = FilterPreset()
      ..id = 1
      ..profileId = 7
      ..name = '只看 A1'
      ..payload = '{}'
      ..createdAt = DateTime(2026);
    final back = BackupCodecTestApi.presetFromJson(
      BackupCodecTestApi.presetToJson(p),
    );
    expect(back.profileId, 7);
    expect(back.name, '只看 A1');
  });
}
