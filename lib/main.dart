import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'screens/login_screen.dart';
import 'screens/projects_screen.dart';
import 'services/alerts.dart';
import 'services/auth.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  await initializeDateFormatting('es');
  await Alerts.init();
  final restored = await AuthService.instance.restore();
  runApp(HogueraApp(signedIn: restored));
}

class HogueraApp extends StatelessWidget {
  const HogueraApp({super.key, required this.signedIn});
  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hoguera',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      home: signedIn ? const ProjectsScreen() : const LoginScreen(),
    );
  }
}
