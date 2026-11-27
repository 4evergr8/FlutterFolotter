import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:rssqlite/database.dart';
import 'package:rssqlite/folo/api.dart';
import 'package:rssqlite/folo/models.dart';

/// 本地缓存与云端同步的唯一入口。
///
/// 同步规则：
/// - 读：界面只从本地库取数据。云端只在「主动更新」时写入本地库，
///   因此打开页面不需要等网络。
/// - 写：[read] / [starred] 只在云端调用成功之后才落库，失败时本地保持原样，
///   因此本地状态只会落后于云端，不会出现"本地已读、云端未读"的错位。
class FoloStore {
  static final FoloStore instance = FoloStore._();

  FoloStore._();

  static const int pageSize = 50;

  static const String _subscriptionsKey = 'subscriptions_synced';

  final AppDatabase _db = AppDatabase();

  // ------------------------------------------------------------ 同步标记

  String _entriesKey(String? feedId, int feedType) => 'entries_synced:$feedId:$feedType';

  /// 订阅是否已经同步过至少一次
  Future<bool> hasSyncedSubscriptions() async {
    final query = _db.select(_db.keyValues)..where((t) => t.key.equals(_subscriptionsKey));
    final row = await query.getSingleOrNull();
    return row != null;
  }

  /// 某个列表（订阅 + 分类）是否已经拉取过至少一页
  Future<bool> hasSyncedEntries({String? feedId, required int feedType}) async {
    final query = _db.select(_db.keyValues)..where((t) => t.key.equals(_entriesKey(feedId, feedType)));
    final row = await query.getSingleOrNull();
    return row != null;
  }

  Future<void> _markSynced(String key) async {
    await _db
        .into(_db.keyValues)
        .insertOnConflictUpdate(
          KeyValuesCompanion.insert(key: key, value: Value(DateTime.now().toIso8601String())),
        );
  }

  // ------------------------------------------------------------ 订阅

  Future<List<FoloSubscription>> subscriptions() async {
    final rows = await _db.select(_db.subscriptions).get();
    return rows.map(_toSubscription).toList();
  }

  Future<void>? _syncingSubscriptions;

  /// 拉取订阅与未读数并覆盖本地，同时清理云端已不存在的订阅。
  ///
  /// 并发调用复用同一个请求：三个列表页可能同时触发首次同步。
  Future<void> syncSubscriptions() {
    return _syncingSubscriptions ??= _pullSubscriptions().whenComplete(
      () => _syncingSubscriptions = null,
    );
  }

  Future<void> _pullSubscriptions() async {
    final api = FoloApi.instance;
    final remote = await api.subscriptions();
    final counts = await api.unreadCounts();

    await _db.batch((batch) {
      for (final item in remote) {
        batch.insert(
          _db.subscriptions,
          SubscriptionsCompanion.insert(
            feedId: item.feedId,
            title: Value(item.displayTitle),
            category: Value(item.category),
            view: Value(item.view),
            feedUrl: Value(item.feed.url),
            siteUrl: Value(item.feed.siteUrl),
            image: Value(item.feed.image),
            unread: Value(counts[item.feedId] ?? 0),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });

    final ids = remote.map((item) => item.feedId).toList();
    if (ids.isEmpty) {
      await _db.delete(_db.subscriptions).go();
    } else {
      await (_db.delete(_db.subscriptions)..where((t) => t.feedId.isNotIn(ids))).go();
    }

    await _markSynced(_subscriptionsKey);
  }

  Future<int> totalUnread() async {
    final rows = await _db.select(_db.subscriptions).get();
    return rows.fold<int>(0, (sum, row) => sum + row.unread);
  }

  /// 有星标条目的订阅 id
  Future<Set<String>> starredFeedIds() async {
    final rows = await (_db.select(
      _db.entries,
    )..where((t) => t.starred.equals(true))).get();
    return rows.map((row) => row.feedId).toSet();
  }

  // ------------------------------------------------------------ 条目

  Future<List<FoloEntry>> localEntries({String? feedId, required int feedType}) async {
    final query = _db.select(_db.entries);
    if (feedId != null) query.where((t) => t.feedId.equals(feedId));
    if (feedType == 0) query.where((t) => t.read.equals(false));
    if (feedType == 2) query.where((t) => t.starred.equals(true));
    query.orderBy([(t) => OrderingTerm(expression: t.publishedAt, mode: OrderingMode.desc)]);

    final rows = await query.get();
    return rows.map(_toEntry).toList();
  }

  /// 本地最早一条的时间，作为下一页游标；本地为空时返回 null。
  Future<DateTime?> oldestLocalPublishedAt({String? feedId, required int feedType}) async {
    final query = _db.select(_db.entries);
    if (feedId != null) query.where((t) => t.feedId.equals(feedId));
    if (feedType == 0) query.where((t) => t.read.equals(false));
    if (feedType == 2) query.where((t) => t.starred.equals(true));
    query.orderBy([(t) => OrderingTerm(expression: t.publishedAt, mode: OrderingMode.asc)]);
    query.limit(1);

    final rows = await query.get();
    if (rows.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(rows.first.publishedAt);
  }

  /// 拉一页写入本地，并把这一页返回给调用方用于推进游标。
  Future<List<FoloEntry>> fetchEntriesPage({
    String? feedId,
    required int feedType,
    DateTime? olderThan,
  }) async {
    final list = await FoloApi.instance.entries(
      feedId: feedId,
      read: feedType == 0 ? false : null,
      isCollection: feedType == 2 ? true : null,
      limit: pageSize,
      withContent: true,
      olderThan: olderThan,
    );

    await _upsertEntries(list);
    await _markSynced(_entriesKey(feedId, feedType));
    return list;
  }

  Future<void> _upsertEntries(List<FoloEntry> list) async {
    if (list.isEmpty) return;
    await _db.batch((batch) {
      for (final entry in list) {
        batch.insert(
          _db.entries,
          EntriesCompanion.insert(
            id: entry.id,
            feedId: Value(entry.feed.id),
            title: Value(entry.title),
            url: Value(entry.url),
            description: Value(entry.description),
            content: Value(entry.content),
            author: Value(entry.author),
            publishedAt: Value(entry.publishedAt.millisecondsSinceEpoch),
            mediaJson: Value(
              jsonEncode([
                for (final media in entry.media) {'url': media.url, 'type': media.type},
              ]),
            ),
            read: Value(entry.read),
            starred: Value(entry.starred),
            view: Value(entry.view),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  // ------------------------------------------------------------ 批量状态变更
  // 全部遵循「云端成功 -> 再写本地」。

  Future<void> markRead(List<String> entryIds) async {
    if (entryIds.isEmpty) return;
    await FoloApi.instance.markRead(entryIds);
    await _writeRead(entryIds, true);
  }

  Future<void> markUnread(List<String> entryIds) async {
    if (entryIds.isEmpty) return;
    final succeeded = <String>[];
    try {
      for (final id in entryIds) {
        await FoloApi.instance.markUnread(id);
        succeeded.add(id);
      }
    } finally {
      // 中途失败时，只把确实已在云端生效的那些写进本地
      if (succeeded.isNotEmpty) await _writeRead(succeeded, false);
    }
  }

  Future<void> star(Map<String, int> viewByEntryId) async {
    if (viewByEntryId.isEmpty) return;
    final succeeded = <String>[];
    try {
      for (final item in viewByEntryId.entries) {
        await FoloApi.instance.star(item.key, item.value);
        succeeded.add(item.key);
      }
    } finally {
      if (succeeded.isNotEmpty) await _writeStarred(succeeded, true);
    }
  }

  Future<void> unstar(List<String> entryIds) async {
    if (entryIds.isEmpty) return;
    final succeeded = <String>[];
    try {
      for (final id in entryIds) {
        await FoloApi.instance.unstar(id);
        succeeded.add(id);
      }
    } finally {
      if (succeeded.isNotEmpty) await _writeStarred(succeeded, false);
    }
  }

  Future<void> _writeRead(List<String> ids, bool value) async {
    // 未读数是云端聚合出来的，本地只能按变化量增减，才能让订阅列表的角标保持正确
    final rows = await (_db.select(_db.entries)..where((t) => t.id.isIn(ids))).get();
    final delta = <String, int>{};
    for (final row in rows) {
      if (row.read == value) continue;
      delta[row.feedId] = (delta[row.feedId] ?? 0) + (value ? -1 : 1);
    }

    await (_db.update(_db.entries)..where((t) => t.id.isIn(ids))).write(
      EntriesCompanion(read: Value(value)),
    );

    for (final item in delta.entries) {
      if (item.key.isEmpty || item.value == 0) continue;
      await _db.customUpdate(
        'UPDATE subscriptions SET unread = MAX(0, unread + ?) WHERE feed_id = ?',
        variables: [Variable.withInt(item.value), Variable.withString(item.key)],
        updates: {_db.subscriptions},
      );
    }
  }

  Future<void> _writeStarred(List<String> ids, bool value) async {
    await (_db.update(_db.entries)..where((t) => t.id.isIn(ids))).write(
      EntriesCompanion(starred: Value(value)),
    );
  }

  // ------------------------------------------------------------ 映射

  FoloSubscription _toSubscription(Subscription row) {
    return FoloSubscription(
      feedId: row.feedId,
      title: row.title,
      category: row.category,
      view: row.view,
      unread: row.unread,
      feed: FoloFeed(
        id: row.feedId,
        title: row.title,
        url: row.feedUrl,
        siteUrl: row.siteUrl,
        image: row.image,
        description: '',
        errorMessage: '',
      ),
    );
  }

  FoloEntry _toEntry(Entry row) {
    final media = <FoloMedia>[];
    if (row.mediaJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(row.mediaJson);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              media.add(FoloMedia(url: '${item['url'] ?? ''}', type: '${item['type'] ?? ''}'));
            }
          }
        }
      } catch (_) {
        // 媒体字段损坏时忽略，不影响正文
      }
    }

    return FoloEntry(
      id: row.id,
      title: row.title,
      url: row.url,
      description: row.description,
      content: row.content,
      author: row.author,
      authorAvatar: '',
      publishedAt: DateTime.fromMillisecondsSinceEpoch(row.publishedAt),
      media: media,
      feed: FoloFeed(
        id: row.feedId,
        title: '',
        url: '',
        siteUrl: '',
        image: '',
        description: '',
        errorMessage: '',
      ),
      view: row.view,
      read: row.read,
      starred: row.starred,
    );
  }
}
