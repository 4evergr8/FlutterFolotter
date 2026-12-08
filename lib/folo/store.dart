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
/// - 条目状态：云端的已读/星标不写回本地，拉下来的条目一律未读、未星标；
///   本地的已读/星标改动则单向同步到云端。
/// - 写：[read] / [starred] 只在云端调用成功之后才改写本地，失败时保持原样。
/// - 云端已删除的订阅，连同它的条目一起从本地删除。
class FoloStore {
  static final FoloStore instance = FoloStore._();

  FoloStore._();

  /// 单次请求的条数上限，服务端超过 100 会静默截断
  static const int refreshLimit = 100;

  AppDatabase get _db => db;

  // ------------------------------------------------------------ 订阅

  Future<List<FoloSubscription>> subscriptions() async {
    final rows = await _db.select(_db.subscriptions).get();

    // 三个角标数字都来自本地条目，一次聚合查出来
    final counts = {
      for (final row in await _db
          .customSelect(
            'SELECT feed_id, COUNT(*) AS total, SUM(starred) AS starred '
            'FROM entries GROUP BY feed_id',
            readsFrom: {_db.entries},
          )
          .get())
        row.read<String>('feed_id'): row,
    };

    return rows.map((row) => _toSubscription(row, counts[row.feedId])).toList();
  }

  Future<void>? _syncingSubscriptions;

  /// 拉取订阅并覆盖本地，同时清理云端已不存在的订阅与其条目。
  ///
  /// 并发调用复用同一个请求：三个列表页可能同时触发首次同步。
  Future<void> syncSubscriptions() {
    return _syncingSubscriptions ??= _pullSubscriptions().whenComplete(
      () => _syncingSubscriptions = null,
    );
  }

  Future<void> _pullSubscriptions() async {
    final remote = await FoloApi.instance.subscriptions();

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
            syncedAt: Value(synced[item.feedId] ?? 0),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });

    // 云端已删除的订阅，连它的条目一起清掉
    final ids = remote.map((item) => item.feedId).toList();
    if (ids.isEmpty) {
      await _db.delete(_db.subscriptions).go();
      await _db.delete(_db.entries).go();
    } else {
      await (_db.delete(
        _db.subscriptions,
      )..where((t) => t.feedId.isNotIn(ids))).go();
      await (_db.delete(
        _db.entries,
      )..where((t) => t.feedId.isNotIn(ids))).go();
    }

    await _recountUnread();
  }

  Future<int> totalUnread() async {
    final rows = await _db.select(_db.subscriptions).get();
    return rows.fold<int>(0, (sum, row) => sum + row.unread);
  }

  /// 未读数完全按本地条目统计，不再使用云端 /reads 的聚合值。
  Future<void> _recountUnread() async {
    await _db.customUpdate(
      'UPDATE subscriptions SET unread = (SELECT COUNT(*) FROM entries e '
      'WHERE e.feed_id = subscriptions.feed_id AND e.read = 0)',
      updates: {_db.subscriptions},
    );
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

  /// 刷新单个订阅：只拉最新一页 100 条，不翻页，也不删除本地旧条目。
  /// 云端涨到 101 条时，被挤出这一页的那条仍然留在本地。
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

    // 云端的已读/星标不再写回本地：已有条目保持本地状态，新条目一律未读、未星标
    final existing = {
      for (final row
          in await (_db.select(_db.entries)
                ..where((t) => t.id.isIn(list.map((e) => e.id).toList())))
              .get())
        row.id: row,
    };

    await _db.batch((batch) {
      for (final entry in list) {
        final old = existing[entry.id];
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
            read: Value(old?.read ?? false),
            starred: Value(old?.starred ?? false),
            view: Value(entry.view),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });

    await _recountUnread();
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

  /// 星标即已读：星标成功后顺带把这几条标为已读，同样先同步云端再改本地。
  Future<void> star(Map<String, int> viewByEntryId) async {
    if (viewByEntryId.isEmpty) return;
    final succeeded = <String>[];
    try {
      for (final item in viewByEntryId.entries) {
        await FoloApi.instance.star(item.key, item.value);
        succeeded.add(item.key);
      }
    } finally {
      if (succeeded.isNotEmpty) {
        await _writeStarred(succeeded, true);
        await markRead(succeeded);
      }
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
    await (_db.update(_db.entries)..where((t) => t.id.isIn(ids))).write(
      EntriesCompanion(read: Value(value)),
    );
    await _recountUnread();
  }

  Future<void> _writeStarred(List<String> ids, bool value) async {
    await (_db.update(_db.entries)..where((t) => t.id.isIn(ids))).write(
      EntriesCompanion(starred: Value(value)),
    );
  }

  // ------------------------------------------------------------ 映射

  FoloSubscription _toSubscription(Subscription row, QueryRow? count) {
    return FoloSubscription(
      feedId: row.feedId,
      title: row.title,
      category: row.category,
      view: row.view,
      unread: row.unread,
      total: count?.read<int>('total') ?? 0,
      starred: count?.read<int>('starred') ?? 0,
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
