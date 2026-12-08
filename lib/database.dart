import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// 订阅缓存。unread 由本地条目统计得出，不使用云端聚合值。
class Subscriptions extends Table {
  TextColumn get feedId => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  IntColumn get view => integer().withDefault(const Constant(0))();
  TextColumn get feedUrl => text().withDefault(const Constant(''))();
  TextColumn get siteUrl => text().withDefault(const Constant(''))();
  TextColumn get image => text().withDefault(const Constant(''))();
  IntColumn get unread => integer().withDefault(const Constant(0))();

  /// 上次成功刷新条目的时间（毫秒），0 表示从未刷新
  IntColumn get syncedAt => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {feedId};
}

/// 条目缓存。
///
/// [read] 与 [starred] 只由本地操作改写，并从本地单向同步到云端；
/// 拉取条目时不再读取云端的这两个字段。
class Entries extends Table {
  TextColumn get id => text()();
  TextColumn get feedId => text().withDefault(const Constant(''))();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get url => text().withDefault(const Constant(''))();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get content => text().withDefault(const Constant(''))();
  TextColumn get author => text().withDefault(const Constant(''))();

  /// 发布时间（毫秒时间戳），同时作为翻页游标
  IntColumn get publishedAt => integer().withDefault(const Constant(0))();

  /// 媒体列表的 JSON 原文
  TextColumn get mediaJson => text().withDefault(const Constant(''))();
  BoolColumn get read => boolean().withDefault(const Constant(false))();
  BoolColumn get starred => boolean().withDefault(const Constant(false))();
  IntColumn get view => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 账号凭据。账号、密码与 session token 全部明文保存，随数据库一起导出。
class Credentials extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get email => text().withDefault(const Constant(''))();
  TextColumn get password => text().withDefault(const Constant(''))();
  TextColumn get token => text().withDefault(const Constant(''))();
  TextColumn get user => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Subscriptions, Entries, Credentials])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'app_database'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) => m.createAll(),
  );
}

AppDatabase _db = AppDatabase();

/// 全应用共用的数据库连接。导入数据库后会被替换成新连接。
AppDatabase get db => _db;

void reopenDatabase() => _db = AppDatabase();
