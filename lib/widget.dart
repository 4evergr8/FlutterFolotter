import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rssqlite/folo/models.dart';
import 'package:rssqlite/main.dart';
import 'package:rssqlite/view/add.dart';
import 'package:rssqlite/view/feed.dart';
import 'package:rssqlite/view/settings.dart';

class BottomNavBar extends StatefulWidget {
  final FoloUser user;
  final VoidCallback onSignedOut;

  const BottomNavBar({super.key, required this.user, required this.onSignedOut});

  @override
  State<BottomNavBar> createState() => _BottomNavBarState();
}

class _BottomNavBarState extends State<BottomNavBar> {
  int _selectedIndex = 0;
  int _reloadTick = 0;
  late final PageController _pageController;

  // feedType: 0 = 未读, 1 = 所有, 2 = 星标
  List<Widget> _buildPages() => <Widget>[
    SubscriptionScreen(key: ValueKey('unread-$_reloadTick'), feedType: 0),
    SubscriptionScreen(key: ValueKey('all-$_reloadTick'), feedType: 1),
    SubscriptionScreen(key: ValueKey('starred-$_reloadTick'), feedType: 2),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _selectedIndex);
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    _pageController.jumpToPage(index);
  }

  /// 设置页或添加页可能改变订阅关系，返回后重建列表以重新拉取。
  Future<void> _pushAndReload(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (context) => page));
    if (!mounted) return;
    setState(() => _reloadTick++);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectedIndex == 0
              ? '未读订阅'
              : _selectedIndex == 1
              ? '所有订阅'
              : '星标订阅',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => _pushAndReload(
              SettingsScreen(user: widget.user, onSignedOut: widget.onSignedOut),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => _pushAndReload(const AddSubscriptionScreen()),
          ),
        ],
      ),
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        children: _buildPages(),
        onPageChanged: (index) => setState(() => _selectedIndex = index),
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
        currentIndex: _selectedIndex,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        unselectedItemColor: Theme.of(context).colorScheme.secondary,
        backgroundColor: Theme.of(context).colorScheme.surface,
        onTap: _onItemTapped,
        type: BottomNavigationBarType.fixed,
      ),
    );
  }
}

VoidCallback showSnackBarGlobal(String type, String text) {
  final messenger = scaffoldMessengerKey.currentState;
  if (messenger == null) return () {};

  final context = messenger.context;

  if (type == "load") {
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(hours: 1),
        content: Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  } else if (type == "success") {
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 1),
        content: GestureDetector(
          onTap: () {
            Clipboard.setData(ClipboardData(text: text));
          },
          child: Row(
            children: [
              Icon(Icons.check_circle, size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 3),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
    );
  } else {
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        content: GestureDetector(
          onTap: () {
            Clipboard.setData(ClipboardData(text: text));
          },
          child: Row(
            children: [
              Icon(Icons.error, size: 16, color: Theme.of(context).colorScheme.error),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
    );
  }

  return () {
    scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
  };
}
