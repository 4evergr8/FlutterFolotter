import 'dart:io';

import 'package:folotter/database.dart';
import 'package:folotter/folo/api.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 数据库文件位置，与 drift_flutter 的默认位置一致。
Future<File> _databaseFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File(p.join(dir.path, 'app_database.sqlite'));
}

/// 导出：用 VACUUM INTO 生成一份完整快照（含账号与密码），放到临时目录。
Future<File> exportDatabase() async {
  final now = DateTime.now();
  final stamp =
      '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
      '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
  final target = File(p.join((await getTemporaryDirectory()).path, 'folotter-db-$stamp.sqlite'));
  if (await target.exists()) await target.delete();
  await db.customStatement('VACUUM INTO ?', [target.path]);
  return target;
}

/// 导入：关闭连接、用选中的文件覆盖数据库、重新打开并读回凭据。
Future<void> importDatabase(String sourcePath) async {
  final target = await _databaseFile();
  await db.close();
  for (final suffix in ['-wal', '-shm', '-journal']) {
    final file = File('${target.path}$suffix');
    if (await file.exists()) await file.delete();
  }
  await File(sourcePath).copy(target.path);
  reopenDatabase();
  await FoloApi.instance.loadCredentials();
}
