// wifi_screen.dart
//
// A full screen for the WiFi connection settings, opened from the Settings
// screen. It just wraps the WiFi card so it has room and never overflows.

import 'package:flutter/material.dart';
import 'wifi_settings_card.dart';
import 'wifi_setup_card.dart';

class WifiScreen extends StatelessWidget {
  const WifiScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('WiFi')),
      body: ListView(
        children: const [
          WifiSetupCard(),
          WifiSettingsCard(),
        ],
      ),
    );
  }
}
