import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/services/crypto_worker.dart';
import 'package:piecework/data/services/secure_backup_service.dart';

/// 加解密挪到后台 isolate 后必须仍然正确（否则备份/还原会坏）
void main() {
  test('后台加密 → 主线程解密，内容一致', () async {
    final unit = utf8.encode('计件备份 abc123');
    final buf = <int>[];
    for (var i = 0; i < 200; i++) {
      buf.addAll(unit);
    }
    final plain = Uint8List.fromList(buf);
    final enc = await encryptInBackground(plain, 'pw123456');
    final back = SecureBackupService.decryptBytes(
      enc,
      SecureBackupService.deriveKey('pw123456'),
    );
    expect(utf8.decode(back), utf8.decode(plain));
  });

  test('后台解密：密码错要抛异常，不能返回垃圾', () async {
    final plain = Uint8List.fromList(utf8.encode('x' * 500));
    final enc = await encryptInBackground(plain, 'right-pw');
    await expectLater(
      decryptInBackground(enc, 'wrong-pw'),
      throwsA(isA<FormatException>()),
    );
  });

  test('后台解密正确密码能还原', () async {
    final plain = Uint8List.fromList(utf8.encode('hello'));
    final enc = await encryptInBackground(plain, 'p');
    expect(utf8.decode(await decryptInBackground(enc, 'p')), 'hello');
  });
}
