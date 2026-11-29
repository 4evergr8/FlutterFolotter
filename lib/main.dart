import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'folo/api.dart';
import 'theme/theme.dart';
import 'theme/util.dart';
import 'widget.dart';

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // 只读本地保存的账号密码与 token，不发请求、不做任何校验
  await FoloApi.instance.loadCredentials();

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
      title: 'Folotter',
      debugShowCheckedModeBanner: false,
      theme: brightness == Brightness.light ? theme.light() : theme.dark(),
      home: const BottomNavBar(),
    );
  }
}
