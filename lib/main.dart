import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'folo/api.dart';
import 'folo/models.dart';
import 'theme/theme.dart';
import 'theme/util.dart';
import 'view/login.dart';
import 'widget.dart';

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final brightness = View.of(context).platformDispatcher.platformBrightness;
    TextTheme textTheme = createTextTheme(context, "Noto Sans", "Noto Sans");
    MaterialTheme theme = MaterialTheme(textTheme);

    return MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      title: 'Folo',
      debugShowCheckedModeBanner: false,
      theme: brightness == Brightness.light ? theme.light() : theme.dark(),
      home: const AuthGate(),
    );
  }
}

/// 冷启动先尝试用本地保存的 token 恢复会话，未登录则进入登录页。
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  FoloUser? _user;
  bool _restoring = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final user = await FoloApi.instance.restore();
    if (!mounted) return;
    setState(() {
      _user = user;
      _restoring = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_user == null) {
      return LoginScreen(
        onSignedIn: (user) {
          setState(() => _user = user);
        },
      );
    }

    return BottomNavBar(
      user: _user!,
      onSignedOut: () {
        setState(() => _user = null);
      },
    );
  }
}
