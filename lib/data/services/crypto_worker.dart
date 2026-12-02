import 'dart:isolate';
import 'dart:typed_data';

import 'secure_backup_service.dart';

/// 把「PBKDF2 派生密钥 + AES-256-GCM」放到**后台 isolate**。
///
/// 这两步是纯 CPU：12 万次 PBKDF2 + 几十 MB 的 GCM，在主线程上要好几秒，
/// 用户看到的就是「点了还原，卡几秒才反应」。
Future<Uint8List> decryptInBackground(Uint8List blob, String password) {
  return Isolate.run(() {
    final key = SecureBackupService.deriveKey(password);
    return SecureBackupService.decryptBytes(blob, key);
  });
}

/// 用给定密码加密（分享码用）
Future<Uint8List> encryptInBackground(Uint8List plain, String password) {
  return Isolate.run(() {
    final key = SecureBackupService.deriveKey(password);
    return SecureBackupService.encryptBytes(plain, key);
  });
}
