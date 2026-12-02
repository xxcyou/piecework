import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:isar_community/isar.dart';

import '../db_schemas.dart';
import 'backup_service.dart';
import 'photo_service.dart';

/// 在**后台 isolate** 里打包备份。
///
/// 为什么必须这样：打包要读全部照片并写 zip，几十 MB 的活儿放在主 isolate 上
/// 实测会把 UI 卡 7 秒，直接触发 ANR（系统弹「应用无响应」）。
///
/// Isar 支持同一目录、同名数据库在多个 isolate 里各开一个句柄（共享同一份数据），
/// 这里只读不写，做完就 close 掉自己那个句柄。
Future<Uint8List> buildBackupInBackground(String directory) {
  return Isolate.run(() => _build(directory));
}

Future<Uint8List> _build(String directory) async {
  final isar = await Isar.open(kDbSchemas, directory: directory, name: 'piecework');
  try {
    PhotoService.instance.prime(Directory(directory));
    return await BackupService(isar).createBackup();
  } finally {
    await isar.close();
  }
}
