// wifi_settings_card.dart
//
// A self-contained card for the settings screen: type the ESP32's IP address,
// connect / disconnect, and see the WiFi connection status.
// Drop `const WifiSettingsCard()` into settings_screen.dart.

import 'dart:async';
import 'package:flutter/material.dart';
import 'ble_service.dart';
import 'wifi_service.dart';

class WifiSettingsCard extends StatefulWidget {
  const WifiSettingsCard({super.key});

  @override
  State<WifiSettingsCard> createState() => _WifiSettingsCardState();
}

class _WifiSettingsCardState extends State<WifiSettingsCard> {
  final _wifi = WifiService.instance;
  final _controller = TextEditingController();
  StreamSubscription<bool>? _sub;
  StreamSubscription<String>? _bleSub;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fillHost(_wifi.host);
    _wifi.savedHost().then(_fillHost);
    _sub = _wifi.connectionStream.listen((_) {
      _fillHost(_wifi.host);
      if (mounted) setState(() {});
    });
    // The ESP32 reports its address over Bluetooth: show it here as soon as it arrives.
    final ble = BleService.instance;
    if (ble.wifiStatus.startsWith('ip:')) _fillHost(ble.wifiStatus.substring(3));
    _bleSub = ble.wifiStatusStream.listen((status) {
      if (status.startsWith('ip:')) _fillHost(status.substring(3));
    });
  }

  void _fillHost(String? h) {
    if (h == null || h.isEmpty || !mounted) return;
    if (_controller.text != h) setState(() => _controller.text = h);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bleSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final ok = await _wifi.connect(_controller.text);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'WiFi connected'
            : 'Could not connect. Check the IP address and that your phone is on the same WiFi. It will keep retrying.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _wifi.isConnected;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(connected ? Icons.wifi : Icons.wifi_off, color: connected ? Colors.green : Colors.grey),
                const SizedBox(width: 8),
                const Text('WiFi connection', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text(
                  connected ? 'Connected' : (_wifi.isActive ? 'Retrying...' : 'Not connected'),
                  style: TextStyle(color: connected ? Colors.green : Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'ESP32 IP address',
                hintText: 'e.g. 192.168.1.50',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton(
                  onPressed: _busy ? null : _connect,
                  child: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(connected ? 'Reconnect' : 'Connect'),
                ),
                const SizedBox(width: 8),
                if (_wifi.isActive)
                  OutlinedButton(
                    onPressed: () async {
                      await _wifi.disconnect();
                      if (mounted) setState(() {});
                    },
                    child: const Text('Disconnect'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Filled in automatically when the device is connected over Bluetooth. '
              'Enter an address here only as a fallback. The phone must be on the same network.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
