import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:folotter/folo/models.dart';
import 'package:folotter/folo/store.dart';
import 'package:folotter/view/reader.dart';
import 'package:folotter/widget.dart';

/// 一组订阅下的条目列表。单个订阅就是只有一个 feedId 的特例。
///
/// feedType: 0 = 未读, 1 = 所有, 2 = 星标。
/// 列表只从本地库读；下拉刷新时把这些订阅的最新一页拉下来写库，不翻页。
class EntryListScreen extends StatefulWidget {
  final List<String> feedIds;
  final String title;
  final int feedType;

  const EntryListScreen({
    super.key,
    required this.feedIds,
    required this.title,
    required this.feedType,
  });

  @override
  State<EntryListScreen> createState() => _EntryListScreenState();
}

class _EntryListScreenState extends State<EntryListScreen> {
  late int _feedType = widget.feedType;

  List<FoloEntry> _entries = [];

  bool _loading = true;
  bool _refreshing = false;

  bool _selecting = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _render();
  }

  // ------------------------------------------------------------ 数据

  Future<void> _render() async {
    final list = await FoloStore.instance.localEntries(
      feedIds: widget.feedIds,
      feedType: _feedType,
    );
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  /// 主动更新：只刷新这些订阅的最新一页，本地旧条目保留。
  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final store = FoloStore.instance;
      final failed = await store.refreshFeeds(widget.feedIds);
      // 新条目可能带来未读变化，顺手把角标数字对齐云端
      await store.syncUnreadCounts();
      await _render();
      if (failed > 0 && mounted) {
        showSnackBarGlobal("error", "$failed 个订阅更新失败");
      }
    } catch (e) {
      if (!mounted) return;
      showSnackBarGlobal("error", "$e");
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _open(int index) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ReaderScreen(entries: _entries, initialIndex: index),
      ),
    );
    if (!mounted) return;
    // 阅读页可能改了已读/星标，回列表直接按本地库重画
    await _render();
  }

  // ------------------------------------------------------------ 批量操作

  void _toggleSelection(FoloEntry entry) {
    setState(() {
      if (!_selecting) {
        _selecting = true;
        _selected
          ..clear()
          ..add(entry.id);
        return;
      }
      if (_selected.contains(entry.id)) {
        _selected.remove(entry.id);
        if (_selected.isEmpty) _selecting = false;
      } else {
        _selected.add(entry.id);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Future<void> _runBatch(
    String label,
    Future<void> Function(List<String> ids) action,
  ) async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;

    final close = showSnackBarGlobal("load", "正在同步到云端...");
    try {
      await action(ids);
      close();
      if (!mounted) return;
      _exitSelection();
      await _render();
      showSnackBarGlobal("success", "$label ${ids.length} 条");
    } catch (e) {
      close();
      if (!mounted) return;
      // 云端失败时本地状态不变，列表保持原样
      showSnackBarGlobal("error", "$e");
    }
  }

  Future<void> _batchStar() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final viewByEntryId = {
      for (final entry in _entries)
        if (_selected.contains(entry.id)) entry.id: entry.view,
    };

    final close = showSnackBarGlobal("load", "正在同步到云端...");
    try {
      await FoloStore.instance.star(viewByEntryId);
      close();
      if (!mounted) return;
      _exitSelection();
      await _render();
      showSnackBarGlobal("success", "已星标 ${ids.length} 条");
    } catch (e) {
      close();
      if (!mounted) return;
      showSnackBarGlobal("error", "$e");
    }
  }

  // ------------------------------------------------------------ 渲染

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: _exitSelection,
              )
            : null,
        title: Text(_selecting ? '已选 ${_selected.length}' : widget.title),
        actions: _selecting
            ? [
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selected.length == _entries.length) {
                        _selected.clear();
                        _selecting = false;
                      } else {
                        _selected
                          ..clear()
                          ..addAll(_entries.map((e) => e.id));
                      }
                    });
                  },
                  child: const Text('全选'),
                ),
              ]
            : null,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
          ? RefreshIndicator(
              onRefresh: _refresh,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.7,
                  child: Center(
                    child: Text(
                      '当前分类下没有文章\n下拉刷新',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colorScheme.primary.withAlpha(160),
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _entries.length,
                itemBuilder: (context, index) => _buildCard(context, index),
              ),
            ),
      bottomNavigationBar: _selecting
          ? _buildActionBar(colorScheme)
          : _buildNavBar(colorScheme),
    );
  }

  Widget _buildCard(BuildContext context, int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final entry = _entries[index];
    final thumbnail = entry.thumbnail;
    final isUnread = !entry.read;
    final isSelected = _selected.contains(entry.id);

    const double imageWidth = 100.0;
    const double imageHeight = 74.0;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isSelected
            ? BorderSide(color: colorScheme.primary, width: 1.5)
            : BorderSide.none,
      ),
      color: isSelected ? colorScheme.primaryContainer.withAlpha(40) : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (_selecting) {
            _toggleSelection(entry);
          } else {
            _open(index);
          }
        },
        onLongPress: () => _toggleSelection(entry),
        child: Padding(
          padding: const EdgeInsets.all(14.0),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_selecting) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 10),
                        child: Icon(
                          isSelected
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.outline,
                        ),
                      ),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title.isEmpty ? '(无标题)' : entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            entry.summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isUnread)
                      Padding(
                        padding: const EdgeInsets.only(left: 8, top: 6),
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    if (thumbnail.isNotEmpty) ...[
                      const SizedBox(width: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CachedNetworkImage(
                          imageUrl: thumbnail,
                          width: imageWidth,
                          height: imageHeight,
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          placeholder: (context, url) => Container(
                            width: imageWidth,
                            height: imageHeight,
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.3),
                            alignment: Alignment.center,
                            child: const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                              ),
                            ),
                          ),
                          errorWidget: (context, url, error) => Container(
                            width: imageWidth,
                            height: imageHeight,
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.3),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.broken_image,
                              size: 20,
                              color: colorScheme.outline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        entry.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.starred) ...[
                          Icon(
                            Icons.star,
                            size: 12,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          _formatDate(entry.publishedAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionBar(ColorScheme colorScheme) {
    return BottomAppBar(
      elevation: 4,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          IconButton(
            tooltip: '批量已读',
            icon: const Icon(Icons.done_all),
            color: colorScheme.primary,
            onPressed: () => _runBatch('已标记已读', FoloStore.instance.markRead),
          ),
          IconButton(
            tooltip: '批量未读',
            icon: const Icon(Icons.remove_done),
            color: colorScheme.primary,
            onPressed: () => _runBatch('已标记未读', FoloStore.instance.markUnread),
          ),
          IconButton(
            tooltip: '批量星标',
            icon: const Icon(Icons.star),
            color: Colors.amber,
            onPressed: _batchStar,
          ),
          IconButton(
            tooltip: '批量取消星标',
            icon: const Icon(Icons.star_border),
            color: colorScheme.outline,
            onPressed: () => _runBatch('已取消星标', FoloStore.instance.unstar),
          ),
        ],
      ),
    );
  }

  Widget _buildNavBar(ColorScheme colorScheme) {
    return BottomNavigationBar(
      items: const [
        BottomNavigationBarItem(
          icon: Icon(Icons.mark_as_unread_outlined),
          activeIcon: Icon(Icons.mark_as_unread),
          label: '未读',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.rss_feed_outlined),
          activeIcon: Icon(Icons.rss_feed),
          label: '所有',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.star_outline),
          activeIcon: Icon(Icons.star),
          label: '星标',
        ),
      ],
      currentIndex: _feedType,
      selectedItemColor: colorScheme.primary,
      unselectedItemColor: colorScheme.secondary,
      type: BottomNavigationBarType.fixed,
      onTap: (index) {
        setState(() {
          _feedType = index;
          _loading = true;
          _selecting = false;
          _selected.clear();
        });
        _render();
      },
    );
  }
}
