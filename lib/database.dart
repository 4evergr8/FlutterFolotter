import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// 订阅缓存。unread 直接来自云端 /reads，不本地推算。
class Subscriptions extends Table {
  TextColumn get feedId => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  IntColumn get view => integer().withDefault(const Constant(0))();
  TextColumn get feedUrl => text().withDefault(const Constant(''))();
  TextColumn get siteUrl => text().withDefault(const Constant(''))();
  TextColumn get image => text().withDefault(const Constant(''))();
  IntColumn get unread => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {feedId};
}

/// 条目缓存。
///
/// [read] 与 [starred] 是云端状态的镜像：只有云端调用成功后才允许改写，
/// 因此本地永远落后于云端而不会超前，避免出现"本地已读、云端未读"的错位。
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

/// 同步元信息，例如上次同步时间。
class KeyValues extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Subscriptions, Entries, KeyValues])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'app_database'));

  @override
  int get schemaVersion => 2;
}
