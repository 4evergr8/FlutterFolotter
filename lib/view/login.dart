import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../folo/api.dart';
import '../folo/models.dart';

/// Folo 账号登录。支持直接粘贴 `folo://auth?token=xxx` 深链，
/// 也支持粘贴一次性 token 或已登录的会话 token。
class LoginScreen extends StatefulWidget {
  final ValueChanged<FoloUser> onSignedIn;

  const LoginScreen({super.key, required this.onSignedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      setState(() => _controller.text = data!.text!.trim());
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final input = _controller.text.trim();
    if (input.isEmpty) {
      setState(() => _error = '请先填入 token');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final user = await FoloApi.instance.signIn(input);
      if (!mounted) return;
      widget.onSignedIn(user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.rss_feed, size: 56, color: colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    '登录 Folo',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '粘贴 folo://auth?token=... 授权链接，或直接粘贴 token',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant, height: 1.5),
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 4,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      hintText: 'folo://auth?token=...',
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
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: colorScheme.error, fontSize: 13)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('登录', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    '授权链接可在 app.folo.is 生成；链接为一次性凭据，复制后请勿先打开客户端。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: colorScheme.outline, height: 1.6),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
