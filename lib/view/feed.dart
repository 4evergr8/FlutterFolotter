import 'package:cached_network_image/cached_network_image.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:folotter/folo/models.dart';
import 'package:folotter/folo/store.dart';
import 'package:folotter/view/article.dart';
import 'package:folotter/widget.dart';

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

  /// 被收起的分组名，默认全部展开
  final Set<String> _collapsed = {};

  bool _syncing = false;
  int _done = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  /// 主动更新：先同步订阅与未读数，再把每个订阅的最新条目各拉一遍。
  /// 最久没刷新过的订阅排在最前面。
  Future<void> _sync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _done = 0;
      _total = 0;
    });

    try {
      final store = FoloStore.instance;
      await store.syncSubscriptions();
      await _render();

      final failed = await store.refreshAllFeeds(
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
          });
        },
      );

      await _render();
      if (failed > 0) showSnackBarGlobal("error", "$failed 个订阅更新失败");
    } catch (e) {
      if (!mounted) return;
      showSnackBarGlobal("error", "$e");
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _render() async {
    final store = FoloStore.instance;
    var visible = await store.subscriptions();

    if (widget.feedType == 0) {
      visible = visible.where((item) => item.unread > 0).toList();
    } else if (widget.feedType == 2) {
      final starredFeedIds = await store.starredFeedIds();
      visible = visible
          .where((item) => starredFeedIds.contains(item.feedId))
          .toList();
    }

    final rawGrouped = visible.groupListsBy((item) {
      final category = item.category.trim();
      return category.isEmpty ? '未分组' : category;
    });

    final otherNames = rawGrouped.keys.where((key) => key != '未分组').toList()
      ..sort();
    final Map<String, List<FoloSubscription>> sorted = {};

    if (rawGrouped.containsKey('未分组')) {
      sorted['未分组'] = rawGrouped['未分组']!
        ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    }
    for (final name in otherNames) {
      sorted[name] = rawGrouped[name]!
        ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    }

    if (!mounted) return;
    setState(() {
      _grouped = sorted;
      _loading = false;
    });
  }

  /// 进入整个分组的文章列表（分组下所有订阅）
  Future<void> _openGroup(String name, List<FoloSubscription> feeds) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => EntryListScreen(
          feedIds: feeds.map((item) => item.feedId).toList(),
          title: name,
          feedType: widget.feedType,
        ),
      ),
    );
    _render();
  }

  Widget _buildProgress() {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: _total == 0 ? null : _done / _total,
              minHeight: 3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _total == 0 ? '正在同步订阅列表...' : '正在更新 $_done/$_total 个订阅',
            style: TextStyle(fontSize: 11, color: colorScheme.outline),
          ),
        ],
      ),
    );
  }

  /// 角标跟随当前页签：未读页显示未读数，所有页显示总数，星标页显示星标数
  int _countFor(FoloSubscription item) {
    switch (widget.feedType) {
      case 0:
        return item.unread;
      case 2:
        return item.starred;
      default:
        return item.total;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_grouped.isEmpty) {
      return RefreshIndicator(
        onRefresh: _sync,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            if (_syncing) _buildProgress(),
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.6,
              child: Center(
                child: Text(
                  widget.feedType == 2 ? '还没有星标条目\n下拉刷新' : '没有匹配的订阅源\n下拉刷新',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _sync,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: _grouped.keys.length + (_syncing ? 1 : 0),
        itemBuilder: (context, index) {
          if (_syncing && index == 0) return _buildProgress();

          final groupIndex = _syncing ? index - 1 : index;
          final categoryName = _grouped.keys.elementAt(groupIndex);
          final feedsInGroup = _grouped[categoryName] ?? [];
          final collapsed = _collapsed.contains(categoryName);
          final groupCount = feedsInGroup.fold<int>(
            0,
            (sum, item) => sum + _countFor(item),
          );

          return Card(
            margin: const EdgeInsets.symmetric(vertical: 6),
            elevation: 1,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                InkWell(
                  onTap: () => _openGroup(categoryName, feedsInGroup),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            categoryName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withAlpha(25),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$groupCount',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: collapsed ? '展开' : '收起',
                          icon: Icon(
                            collapsed ? Icons.expand_more : Icons.expand_less,
                          ),
                          color: Theme.of(context).colorScheme.outline,
                          onPressed: () {
                            setState(() {
                              if (collapsed) {
                                _collapsed.remove(categoryName);
                              } else {
                                _collapsed.add(categoryName);
                              }
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                if (!collapsed)
                  ...feedsInGroup.map((item) {
                    final count = _countFor(item);

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      leading: _FeedIcon(subscription: item),
                      title: Text(
                        item.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: count > 0
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: count > 0
                                ? Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer
                                : Colors.grey.shade400,
                          ),
                        ),
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => EntryListScreen(
                              feedIds: [item.feedId],
                              title: item.displayTitle,
                              feedType: widget.feedType,
                            ),
                          ),
                        );
                        // 列表里改的已读/星标已经落库，回来按本地库重画即可
                        _render();
                      },
                    );
                  }),
              ],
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
          BoxShadow(
            color: colorScheme.shadow.withAlpha(20),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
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
