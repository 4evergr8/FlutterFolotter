import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:folotter/folo/api.dart';
import 'package:folotter/folo/models.dart';
import 'package:folotter/folo/store.dart';
import 'package:folotter/service/backup.dart';
import 'package:folotter/widget.dart';
import 'package:share_plus/share_plus.dart';

/// 设置页：邮箱密码登录、session 刷新、数据库导出导入与账号信息。
///
/// 订阅的增删改全部由 Folo 云端负责，这里不提供任何订阅管理入口。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  FoloUser? _user;
  int _subscriptionCount = 0;
  int _totalUnread = 0;
  bool _loading = true;
  bool _saving = false;
  bool _refreshing = false;
  bool _dbBusy = false;
  String? _error;
  String? _refreshError;

  @override
  void initState() {
    super.initState();
    _user = FoloApi.instance.user;
    _emailController.text = FoloApi.instance.email ?? '';
    _load();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final store = FoloStore.instance;
    final subscriptions = await store.subscriptions();
    final unread = await store.totalUnread();
    if (!mounted) return;
    setState(() {
      _subscriptionCount = subscriptions.length;
      _totalUnread = unread;
      _loading = false;
    });
  }

  /// 用输入框里的账号密码登录，成功后保存账号、密码与 session token。
  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _refreshError = null;
    });

    try {
      final user = await FoloApi.instance.signIn(_emailController.text.trim(), _passwordController.text);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _user = user;
        _passwordController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('登录成功，session 已保存')));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  /// 用已保存的账号密码重新登录，换取新的 session token。
  Future<void> _refreshSession() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshError = null;
      _error = null;
    });

    try {
      final user = await FoloApi.instance.refreshSession();
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        _user = user;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('session 已刷新')));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        _refreshError = '$e';
      });
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除凭据'),
        content: const Text('清除后已下载的文章仍然可以阅读，但无法再刷新，也无法重新登录。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('清除', style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await FoloApi.instance.signOut();
    if (!mounted) return;
    setState(() {
      _user = null;
      _emailController.clear();
      _passwordController.clear();
    });
  }

  /// 导出整个数据库文件（含账号与密码），交给系统分享面板另存。
  Future<void> _exportDatabase() async {
    if (_dbBusy) return;
    _dbBusy = true;
    final close = showSnackBarGlobal("load", "正在导出数据库...");
    try {
      final file = await exportDatabase();
      close();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'application/x-sqlite3')]),
      );
    } catch (e) {
      close();
      showSnackBarGlobal("error", "$e");
    } finally {
      _dbBusy = false;
    }
  }

  /// 用选中的 sqlite 文件覆盖本地数据库，不做任何结构检查。
  Future<void> _importDatabase() async {
    if (_dbBusy) return;
    _dbBusy = true;
    try {
      final path = (await FilePicker.pickFile())?.path;
      if (path == null) return;

      final close = showSnackBarGlobal("load", "正在导入数据库...");
      try {
        await importDatabase(path);
        close();
        _user = FoloApi.instance.user;
        _emailController.text = FoloApi.instance.email ?? '';
        _passwordController.clear();
        await _load();
        showSnackBarGlobal("success", "数据库已导入");
      } catch (e) {
        close();
        showSnackBarGlobal("error", "$e");
      }
    } finally {
      _dbBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = _user;
    final hasCredentials = FoloApi.instance.hasCredentials;

    return Scaffold(
      appBar: AppBar(title: const Text('设置', style: TextStyle(fontWeight: FontWeight.bold))),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          _loginCard(theme),
          if (user != null) ...[
            const SizedBox(height: 8),
            _accountCard(theme, user),
          ],
          const SizedBox(height: 8),
          _databaseCard(theme),
          if (hasCredentials) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _refreshing ? null : _refreshSession,
              icon: _refreshing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              label: const Text('刷新 session', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (_refreshError != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(_refreshError!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
              ),
            ],
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _StatCard(label: '订阅数', value: _loading ? '—' : '$_subscriptionCount'),
              ),
              const SizedBox(width: 10),
              Expanded(child: _StatCard(label: '未读', value: _loading ? '—' : '$_totalUnread')),
            ],
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '订阅的新增、修改与删除请在 Folo 官方客户端操作，本应用只负责阅读。',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.outline, height: 1.6),
            ),
          ),
          if (hasCredentials) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(color: theme.colorScheme.error.withAlpha(80)),
              ),
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
              label: const Text('清除凭据', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _loginCard(ThemeData theme) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.person_outline, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                const Text('账号登录', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontSize: 14),
              decoration: _decoration(theme, 'Folo 账号邮箱'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordController,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontSize: 14),
              decoration: _decoration(theme, '密码'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
            ],
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('保存', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            Text(
              '账号密码与 session token 明文保存在本机数据库，仅用于换取 session。',
              style: TextStyle(fontSize: 11, color: theme.colorScheme.outline, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _databaseCard(ThemeData theme) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.storage_outlined, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                const Text('数据库', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _exportDatabase,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('导出'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _importDatabase,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('导入'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '导出文件包含账号、密码与 session token 的明文；导入会直接用选中的文件覆盖本地数据库。',
              style: TextStyle(fontSize: 11, color: theme.colorScheme.outline, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(ThemeData theme, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13),
      filled: true,
      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  Widget _accountCard(ThemeData theme, FoloUser user) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipOval(
              child: user.image.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: user.image,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorWidget: (context, url, error) => _avatarFallback(theme),
                    )
                  : _avatarFallback(theme),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.name.isEmpty ? 'Folo 用户' : user.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatarFallback(ThemeData theme) {
    return Container(
      width: 48,
      height: 48,
      color: theme.colorScheme.primaryContainer,
      alignment: Alignment.center,
      child: Icon(Icons.person, color: theme.colorScheme.onPrimaryContainer),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;

  const _StatCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: theme.colorScheme.primary)),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 12, color: theme.colorScheme.outline)),
          ],
        ),
      ),
    );
  }
}
