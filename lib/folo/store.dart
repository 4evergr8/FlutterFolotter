import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:folotter/database.dart';
import 'package:folotter/folo/api.dart';
import 'package:folotter/folo/models.dart';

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

  /// 单次请求的条数上限，服务端超过 100 会静默截断
  static const int refreshLimit = 100;

  final AppDatabase _db = AppDatabase();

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

    // insertOrReplace 会把没写的列重置成默认值，先把已有的刷新时间取出来保留
    final synced = {
      for (final row in await _db.select(_db.subscriptions).get())
        row.feedId: row.syncedAt,
    };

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
            syncedAt: Value(synced[item.feedId] ?? 0),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });

    final ids = remote.map((item) => item.feedId).toList();
    if (ids.isEmpty) {
      await _db.delete(_db.subscriptions).go();
    } else {
      await (_db.delete(
        _db.subscriptions,
      )..where((t) => t.feedId.isNotIn(ids))).go();
    }
  }

  Future<int> totalUnread() async {
    final rows = await _db.select(_db.subscriptions).get();
    return rows.fold<int>(0, (sum, row) => sum + row.unread);
  }

  /// 只刷新未读数。云端聚合值里没有 0 未读的订阅，所以要按本地订阅逐个覆盖。
  Future<void> syncUnreadCounts() async {
    final counts = await FoloApi.instance.unreadCounts();
    final rows = await _db.select(_db.subscriptions).get();
    await _db.batch((batch) {
      for (final row in rows) {
        batch.update(
          _db.subscriptions,
          SubscriptionsCompanion(unread: Value(counts[row.feedId] ?? 0)),
          where: (t) => t.feedId.equals(row.feedId),
        );
      }
    });
  }

  /// 有星标条目的订阅 id
  Future<Set<String>> starredFeedIds() async {
    final rows = await (_db.select(
      _db.entries,
    )..where((t) => t.starred.equals(true))).get();
    return rows.map((row) => row.feedId).toSet();
  }

  // ------------------------------------------------------------ 条目

  Future<List<FoloEntry>> localEntries({
    List<String>? feedIds,
    required int feedType,
  }) async {
    final query = _db.select(_db.entries);
    if (feedIds != null && feedIds.isNotEmpty) {
      query.where((t) => t.feedId.isIn(feedIds));
    }
    if (feedType == 0) query.where((t) => t.read.equals(false));
    if (feedType == 2) query.where((t) => t.starred.equals(true));
    query.orderBy([
      (t) => OrderingTerm(expression: t.publishedAt, mode: OrderingMode.desc),
    ]);

    final rows = await query.get();
    return rows.map(_toEntry).toList();
  }

  /// 刷新单个订阅：只拉最新一页，不翻页，也不删除本地旧条目。
  Future<void> refreshFeed(String feedId) async {
    final list = await FoloApi.instance.entries(
      feedId: feedId,
      limit: refreshLimit,
      withContent: true,
    );
    await _upsertEntries(list);
    await (_db.update(
      _db.subscriptions,
    )..where((t) => t.feedId.equals(feedId))).write(
      SubscriptionsCompanion(
        syncedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  /// 刷新多个订阅：逐个拉取，单个失败不影响其余。
  ///
  /// 返回失败的订阅数；全部失败时把第一个错误抛出去，避免界面一片安静。
  Future<int> refreshFeeds(List<String> feedIds) async {
    var failed = 0;
    Object? firstError;
    for (final feedId in feedIds) {
      try {
        await refreshFeed(feedId);
      } catch (e) {
        failed++;
        firstError ??= e;
      }
    }
    if (firstError != null && failed == feedIds.length) throw firstError;
    return failed;
  }

  /// 刷新全部订阅：最久没刷新过的排在前面，单个失败不影响其余。
  ///
  /// 返回失败的订阅数。
  Future<int> refreshAllFeeds({
    void Function(int done, int total)? onProgress,
  }) async {
    final rows =
        await (_db.select(_db.subscriptions)..orderBy([
              (t) =>
                  OrderingTerm(expression: t.syncedAt, mode: OrderingMode.asc),
            ]))
            .get();

    var failed = 0;
    for (var i = 0; i < rows.length; i++) {
      try {
        await refreshFeed(rows[i].feedId);
      } catch (_) {
        failed++;
      }
      onProgress?.call(i + 1, rows.length);
    }
    return failed;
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
                for (final media in entry.media)
                  {'url': media.url, 'type': media.type},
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
    final rows = await (_db.select(
      _db.entries,
    )..where((t) => t.id.isIn(ids))).get();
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
        variables: [
          Variable.withInt(item.value),
          Variable.withString(item.key),
        ],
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
              media.add(
                FoloMedia(
                  url: '${item['url'] ?? ''}',
                  type: '${item['type'] ?? ''}',
                ),
              );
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
