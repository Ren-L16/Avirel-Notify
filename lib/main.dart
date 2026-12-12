// main.dart

import 'package:flutter/material.dart';
import 'splash_screen.dart';
import 'history_log.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HistoryLog.instance.load();
  runApp(const AvirelNotifyApp());
}

class AvirelNotifyApp extends StatelessWidget {
  const AvirelNotifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Avirel Notify',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1A1A2E),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}
