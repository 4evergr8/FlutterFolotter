import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:rssqlite/folo/api.dart';
import 'package:rssqlite/folo/models.dart';
import 'package:rssqlite/view/reader.dart';
import 'package:rssqlite/widget.dart';

/// 某个订阅下的条目列表。feedType: 0 = 未读, 1 = 所有, 2 = 星标。
class EntryListScreen extends StatefulWidget {
  final FoloSubscription subscription;
  final int feedType;

  const EntryListScreen({super.key, required this.subscription, required this.feedType});

  @override
  State<EntryListScreen> createState() => _EntryListScreenState();
}

class _EntryListScreenState extends State<EntryListScreen> {
  late int _feedType = widget.feedType;
  List<FoloEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await FoloApi.instance.entries(
        feedId: widget.subscription.feedId,
        read: _feedType == 0 ? false : null,
        isCollection: _feedType == 2 ? true : null,
      );
      if (!mounted) return;
      setState(() {
        _entries = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnackBarGlobal("error", "$e");
    }
  }

  Future<void> _open(int index) async {
    final entry = _entries[index];

    if (!entry.read) {
      entry.read = true;
      FoloApi.instance.markRead([entry.id]).catchError((_) {});
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ReaderScreen(entries: _entries, initialIndex: index),
      ),
    );

    if (!mounted) return;
    _load();
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.subscription.displayTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
          ? RefreshIndicator(
              onRefresh: _load,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.7,
                  child: Center(
                    child: Text(
                      '当前分类下没有文章\n下拉刷新',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colorScheme.primary.withAlpha(160), height: 1.5),
                    ),
                  ),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _entries.length,
                itemBuilder: (context, index) {
                  final entry = _entries[index];
                  final thumbnail = entry.thumbnail;
                  final isUnread = !entry.read;

                  const double imageWidth = 100.0;
                  const double imageHeight = 74.0;

                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _open(index),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: IntrinsicHeight(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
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
                                            color: isUnread
                                                ? colorScheme.onSurface
                                                : colorScheme.onSurface.withValues(alpha: 0.45),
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
                                            color: isUnread
                                                ? colorScheme.onSurfaceVariant
                                                : colorScheme.onSurface.withValues(alpha: 0.45),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (thumbnail.isNotEmpty) ...[
                                    const SizedBox(width: 14),
                                    Opacity(
                                      opacity: isUnread ? 1.0 : 0.6,
                                      child: ClipRRect(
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
                                            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                                            alignment: Alignment.center,
                                            child: const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(strokeWidth: 1.5),
                                            ),
                                          ),
                                          errorWidget: (context, url, error) => Container(
                                            width: imageWidth,
                                            height: imageHeight,
                                            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                                            alignment: Alignment.center,
                                            child: Icon(Icons.broken_image, size: 20, color: colorScheme.outline),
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
                                        color: colorScheme.outline.withValues(alpha: isUnread ? 1.0 : 0.6),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (entry.starred) ...[
                                        Icon(Icons.star, size: 12, color: colorScheme.primary),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        _formatDate(entry.publishedAt),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: colorScheme.outline.withValues(alpha: isUnread ? 1.0 : 0.6),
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
                },
              ),
            ),
      bottomNavigationBar: BottomNavigationBar(
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.mark_as_unread_outlined),
            activeIcon: Icon(Icons.mark_as_unread),
            label: '未读',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.rss_feed_outlined), activeIcon: Icon(Icons.rss_feed), label: '所有'),
          BottomNavigationBarItem(icon: Icon(Icons.star_outline), activeIcon: Icon(Icons.star), label: '星标'),
        ],
        currentIndex: _feedType,
        selectedItemColor: colorScheme.primary,
        unselectedItemColor: colorScheme.secondary,
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          setState(() {
            _feedType = index;
            _loading = true;
          });
          _load();
        },
      ),
    );
  }
}
