// wifi_setup_card.dart
//
// Lets you give the ESP32 its WiFi name and password from the app, over
// Bluetooth, so nothing has to be typed into the Arduino sketch.
// The ESP32 saves them, joins the network, and reports its IP address back.
// The app then connects to that IP over WiFi automatically (see home_screen.dart).

import 'dart:async';
import 'package:flutter/material.dart';
import 'ble_service.dart';

class WifiSetupCard extends StatefulWidget {
  const WifiSetupCard({super.key});

  @override
  State<WifiSetupCard> createState() => _WifiSetupCardState();
}

class _WifiSetupCardState extends State<WifiSetupCard> {
  final _ble = BleService.instance;
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final List<StreamSubscription> _subs = [];

  String _status = 'none';
  bool _hidePassword = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _status = _ble.wifiStatus;
    _ble.refreshWifiStatus(); // pick up the current status when the screen opens
    _subs.addAll([
      _ble.wifiStatusStream.listen((s) {
        if (mounted) setState(() => _status = s);
      }),
      _ble.connectionStream.listen((_) {
        if (mounted) setState(() {});
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _ssid.dispose();
    _password.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send() async {
    final name = _ssid.text.trim();
    if (name.isEmpty) {
      _toast('Enter the WiFi name first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    final ok = await _ble.sendWifiCredentials(name, _password.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) _toast('Could not send to the device. Check the Bluetooth connection.');
  }

  Future<void> _forget() async {
    final ok = await _ble.forgetWifi();
    if (!mounted) return;
    _toast(ok ? 'WiFi removed from the device.' : 'Could not reach the device.');
  }

  ({String text, Color color, IconData icon}) get _statusInfo {
    if (_status == 'connecting') {
      return (text: 'Connecting to WiFi...', color: Colors.orange, icon: Icons.sync);
    }
    if (_status == 'failed') {
      return (
        text: 'Could not connect. Check the name and password. Only 2.4 GHz networks work.',
        color: Colors.red,
        icon: Icons.error_outline,
      );
    }
    if (_status.startsWith('ip:')) {
      return (
        text: 'Connected. Device address: ${_status.substring(3)}',
        color: Colors.green,
        icon: Icons.check_circle_outline,
      );
    }
    return (text: 'No WiFi saved on the device', color: Colors.grey, icon: Icons.wifi_off);
  }

  @override
  Widget build(BuildContext context) {
    final bleConnected = _ble.isConnected;
    final info = _statusInfo;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.router),
                SizedBox(width: 8),
                Text('Set up the device\'s WiFi',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 10),
            if (bleConnected)
              Row(
                children: [
                  Icon(info.icon, size: 18, color: info.color),
                  const SizedBox(width: 6),
                  Expanded(child: Text(info.text, style: TextStyle(color: info.color))),
                ],
              )
            else
              const Text(
                'Connect to the device over Bluetooth first (Settings, then Device connection).',
                style: TextStyle(color: Colors.orange),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _ssid,
              enabled: bleConnected,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'WiFi name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              enabled: bleConnected,
              obscureText: _hidePassword,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'WiFi password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton(
                  onPressed: bleConnected && !_sending ? _send : null,
                  child: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Send to device'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: bleConnected ? _forget : null,
                  child: const Text('Forget WiFi'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'The device saves this and reconnects by itself after a restart. '
              'Use a 2.4 GHz network, and keep your phone on the same network.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
