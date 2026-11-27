import 'package:cached_network_image/cached_network_image.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:rssqlite/folo/models.dart';
import 'package:rssqlite/folo/store.dart';
import 'package:rssqlite/view/article.dart';
import 'package:rssqlite/widget.dart';

/// 订阅列表。feedType: 0 = 未读, 1 = 所有, 2 = 星标。
///
/// 只从本地库渲染，下拉刷新时才向云端拉取并写库。订阅的新增/修改/删除
/// 一律由 Folo 云端完成，本应用只读。
class SubscriptionScreen extends StatefulWidget {
  final int feedType;

  const SubscriptionScreen({super.key, required this.feedType});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  Map<String, List<FoloSubscription>> _grouped = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 打开页面只读本地库；从没同步过时才向云端取一次。
  Future<void> _load() async {
    await _render();
    final store = FoloStore.instance;
    final ready =
        await store.hasSyncedSubscriptions() &&
        (widget.feedType != 2 || await store.hasSyncedEntries(feedType: 2));
    if (!ready) await _sync();
  }

  /// 主动更新：把订阅与未读数写进本地库，再重新渲染。
  Future<void> _sync() async {
    try {
      final store = FoloStore.instance;
      await store.syncSubscriptions();
      if (widget.feedType == 2) {
        // 星标页要先有一批收藏条目，才知道哪些订阅带星标
        await store.fetchEntriesPage(feedType: 2);
      }
      await _render();
    } catch (e) {
      if (!mounted) return;
      showSnackBarGlobal("error", "$e");
    }
  }

  Future<void> _render() async {
    final store = FoloStore.instance;
    var visible = await store.subscriptions();

    if (widget.feedType == 0) {
      visible = visible.where((item) => item.unread > 0).toList();
    } else if (widget.feedType == 2) {
      final starredFeedIds = await store.starredFeedIds();
      visible = visible.where((item) => starredFeedIds.contains(item.feedId)).toList();
    }

    final rawGrouped = visible.groupListsBy((item) {
      final category = item.category.trim();
      return category.isEmpty ? '未分组' : category;
    });

    final otherNames = rawGrouped.keys.where((key) => key != '未分组').toList()..sort();
    final Map<String, List<FoloSubscription>> sorted = {};

    if (rawGrouped.containsKey('未分组')) {
      sorted['未分组'] = rawGrouped['未分组']!..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    }
    for (final name in otherNames) {
      sorted[name] = rawGrouped[name]!..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    }

    if (!mounted) return;
    setState(() {
      _grouped = sorted;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_grouped.isEmpty) {
      return RefreshIndicator(
        onRefresh: _sync,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.7,
            child: Center(
              child: Text(
                widget.feedType == 2 ? '还没有星标条目\n下拉刷新' : '没有匹配的订阅源\n下拉刷新',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.primary, height: 1.5),
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _sync,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: _grouped.keys.length,
        itemBuilder: (context, groupIndex) {
          final categoryName = _grouped.keys.elementAt(groupIndex);
          final feedsInGroup = _grouped[categoryName] ?? [];

          return Card(
            margin: const EdgeInsets.symmetric(vertical: 6),
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
              collapsedBackgroundColor: Theme.of(context).colorScheme.surface,
              title: Text(categoryName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${feedsInGroup.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              initiallyExpanded: true,
              children: feedsInGroup.map((item) {
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  leading: _FeedIcon(subscription: item),
                  title: Text(
                    item.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: item.unread > 0
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${item.unread}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: item.unread > 0
                            ? Theme.of(context).colorScheme.onPrimaryContainer
                            : Colors.grey.shade400,
                      ),
                    ),
                  ),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => EntryListScreen(subscription: item, feedType: widget.feedType),
                      ),
                    );
                    // 列表里改的已读/星标已经落库，回来按本地库重画即可
                    _render();
                  },
                );
              }).toList(),
            ),
          );
        },
      ),
    );
  }
}

class _FeedIcon extends StatelessWidget {
  final FoloSubscription subscription;

  const _FeedIcon({required this.subscription});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final image = subscription.feed.image;

    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colorScheme.surface,
        border: Border.all(color: colorScheme.surface, width: 2),
        boxShadow: [
          BoxShadow(color: colorScheme.shadow.withAlpha(20), blurRadius: 4, offset: const Offset(0, 2)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: image.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: image,
                fit: BoxFit.contain,
                placeholder: (context, url) => const Padding(
                  padding: EdgeInsets.all(4.0),
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                ),
                errorWidget: (context, url, error) =>
                    Icon(Icons.rss_feed, size: 18, color: colorScheme.primary),
              )
            : Icon(Icons.rss_feed, size: 18, color: colorScheme.primary),
      ),
    );
  }
}
