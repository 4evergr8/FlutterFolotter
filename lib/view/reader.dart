import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:rssqlite/folo/api.dart';
import 'package:rssqlite/folo/models.dart';
import 'package:rssqlite/widget.dart';
import 'package:url_launcher/url_launcher.dart';

class ReaderScreen extends StatefulWidget {
  final List<FoloEntry> entries;
  final int initialIndex;

  const ReaderScreen({super.key, required this.entries, required this.initialIndex});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late int _currentIndex;
  final ScrollController _scrollController = ScrollController();
  double _readingProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _scrollController.addListener(_scrollListener);
    _markCurrentRead();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    super.dispose();
  }

  FoloEntry get _entry => widget.entries[_currentIndex];

  void _markCurrentRead() {
    final entry = _entry;
    if (entry.read) return;
    entry.read = true;
    FoloApi.instance.markRead([entry.id]).catchError((_) {});
  }

  void _scrollListener() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;

    setState(() {
      _readingProgress = maxScroll <= 0 ? 0.0 : (currentScroll / maxScroll).clamp(0.0, 1.0);
    });
  }

  Future<void> _toggleRead() async {
    final entry = _entry;
    final next = !entry.read;
    setState(() => entry.read = next);
    try {
      if (next) {
        await FoloApi.instance.markRead([entry.id]);
      } else {
        await FoloApi.instance.markUnread(entry.id);
      }
    } catch (e) {
      showSnackBarGlobal("error", "$e");
    }
  }

  Future<void> _toggleStar() async {
    final entry = _entry;
    final next = !entry.starred;
    setState(() => entry.starred = next);
    try {
      if (next) {
        await FoloApi.instance.star(entry.id, entry.view);
      } else {
        await FoloApi.instance.unstar(entry.id);
      }
    } catch (e) {
      showSnackBarGlobal("error", "$e");
    }
  }

  void _changeEntry(int newIndex) {
    if (newIndex < 0 || newIndex >= widget.entries.length) return;
    setState(() {
      _currentIndex = newIndex;
      _readingProgress = 0.0;
    });
    _scrollController.jumpTo(0);
    _markCurrentRead();
  }

  Future<void> _launchInBrowser(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      showSnackBarGlobal("error", "无法打开链接: $url");
    }
  }

  String _formatTime(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (widget.entries.isEmpty) {
      return const Scaffold(body: Center(child: Text('没有可读的文章')));
    }

    final entry = _entry;
    final isFirst = _currentIndex == 0;
    final isLast = _currentIndex == widget.entries.length - 1;
    final body = entry.body;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop()),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2.0),
          child: LinearProgressIndicator(
            value: _readingProgress,
            backgroundColor: Colors.transparent,
            valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
            minHeight: 2.0,
          ),
        ),
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title.isEmpty ? '(无标题)' : entry.title,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      height: 1.4,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (entry.author.isNotEmpty) ...[
                        Icon(Icons.person_outline, size: 14, color: colorScheme.onSurfaceVariant),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            entry.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 16),
                      ],
                      Icon(Icons.access_time, size: 14, color: colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        _formatTime(entry.publishedAt),
                        style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 1,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              clipBehavior: Clip.antiAlias,
              color: colorScheme.surfaceContainerLow,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: body.trim().isNotEmpty
                    ? HtmlWidget(
                        body,
                        textStyle: TextStyle(fontSize: 16.0, height: 1.6, color: colorScheme.onSurface),
                        onTapUrl: (url) async {
                          await _launchInBrowser(url);
                          return true;
                        },
                      )
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Text('此文章没有可显示的文本内容', style: TextStyle(color: colorScheme.outline)),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        elevation: 4,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new),
              color: isFirst ? colorScheme.outline.withAlpha(76) : colorScheme.primary,
              onPressed: isFirst ? null : () => _changeEntry(_currentIndex - 1),
            ),
            IconButton(
              icon: Icon(entry.read ? Icons.visibility : Icons.visibility_off),
              color: entry.read ? colorScheme.primary : colorScheme.outline.withAlpha(128),
              onPressed: _toggleRead,
            ),
            IconButton(
              icon: const Icon(Icons.language),
              color: colorScheme.primary,
              onPressed: entry.url.isNotEmpty ? () => _launchInBrowser(entry.url) : null,
            ),
            IconButton(
              icon: Icon(entry.starred ? Icons.star : Icons.star_border),
              color: entry.starred ? Colors.amber : colorScheme.primary,
              onPressed: _toggleStar,
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward_ios),
              color: isLast ? colorScheme.outline.withAlpha(76) : colorScheme.primary,
              onPressed: isLast ? null : () => _changeEntry(_currentIndex + 1),
            ),
          ],
        ),
      ),
    );
  }
}
