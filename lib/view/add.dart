import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rssqlite/folo/api.dart';
import 'package:rssqlite/widget.dart';

/// 通过 Folo 官方接口添加订阅，订阅关系保存在 Folo 账号上。
class AddSubscriptionScreen extends StatefulWidget {
  const AddSubscriptionScreen({super.key});

  @override
  State<AddSubscriptionScreen> createState() => _AddSubscriptionScreenState();
}

class _AddSubscriptionScreenState extends State<AddSubscriptionScreen> {
  final TextEditingController _urlController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      setState(() => _urlController.text = data!.text!.trim());
    }
  }

  Future<void> _submit() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      showSnackBarGlobal("error", "请输入订阅链接");
      return;
    }
    if (_submitting) return;

    setState(() => _submitting = true);
    final close = showSnackBarGlobal("load", "正在添加到 Folo...");
    try {
      await FoloApi.instance.subscribe(url);
      close();
      if (!mounted) return;
      Navigator.of(context).pop();
      showSnackBarGlobal("success", "已添加到 Folo 账号");
    } catch (e) {
      close();
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnackBarGlobal("error", "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('添加订阅', style: TextStyle(fontWeight: FontWeight.bold))),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          Text(
            '输入 RSS / Atom 链接，订阅会同步到你的 Folo 账号。',
            style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _urlController,
            minLines: 1,
            maxLines: 3,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: '订阅链接',
              hintText: 'https://example.com/feed.xml',
              filled: true,
              fillColor: colorScheme.surfaceContainerLow,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: IconButton(
                icon: const Icon(Icons.content_paste),
                tooltip: '从剪贴板粘贴',
                onPressed: _paste,
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('添加', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
