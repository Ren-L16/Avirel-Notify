// home_screen.dart

import 'package:flutter/material.dart';
import 'ble_service.dart';
import 'wifi_service.dart';
import 'notification_service.dart';
import 'settings_screen.dart';
import 'history_log.dart';
import 'history_screen.dart';
import 'noise_levels.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _ble = BleService.instance;
  final _wifi = WifiService.instance;

  double _level = 0;
  bool _alert = false;
  bool _connected = false;
  int _lastAlertDetectedMs = 0; // used to ignore the duplicate alert from the second channel

  @override
  void initState() {
    super.initState();
    NotificationService.instance.init();

    _connected = _ble.isConnected || _wifi.isConnected;
    _wifi.autoConnect(); // reconnect to the last used ESP32 WiFi address

    // When the ESP32 reports its WiFi address over Bluetooth, connect to it over WiFi.
    _ble.wifiStatusStream.listen((status) {
      if (status.startsWith('ip:')) _wifi.connect(status.substring(3));
    });

    _ble.levelStream.listen(_onLevel);
    _wifi.levelStream.listen(_onLevel);

    _ble.alertStream.listen(_handleAlert);
    _wifi.alertStream.listen(_handleAlert);

    _ble.connectionStream.listen((_) => _refreshConnected());
    _wifi.connectionStream.listen((_) => _refreshConnected());
  }

  void _onLevel(double db) {
    if (mounted) setState(() => _level = db);
  }

  void _refreshConnected() {
    if (mounted) setState(() => _connected = _ble.isConnected || _wifi.isConnected);
  }

  Future<void> _handleAlert(AlertEvent event) async {
    if (mounted) {
      setState(() {
        _alert = event.active;
        _level = event.db; // keep the displayed number in sync with the alert too
      });
    }
    if (!event.active) return;

    // With Bluetooth and WiFi both connected, the same alert arrives twice.
    // Only handle the first one.
    if ((event.detectedAtMs - _lastAlertDetectedMs).abs() < 1500) return;
    _lastAlertDetectedMs = event.detectedAtMs;

    await NotificationService.instance.showAlert(event.db);
    final notifiedAt = DateTime.now().millisecondsSinceEpoch;
    await HistoryLog.instance.add(LogEntry(
      db: event.db,
      detectedAtMs: event.detectedAtMs,
      receivedAtMs: event.receivedAtMs,
      notifiedAtMs: notifiedAt,
      synced: event.clockSynced,
    ));
  }

  String get _linkLabel {
    if (_ble.isConnected && _wifi.isConnected) return 'Connected (Bluetooth + WiFi)';
    if (_wifi.isConnected) return 'Connected (WiFi)';
    if (_ble.isConnected) return 'Connected (Bluetooth)';
    return 'Not connected';
  }

  @override
  Widget build(BuildContext context) {
    final threshold = NoiseLevels.threshold;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Avirel Notify'),
        actions: [
          IconButton(
            tooltip: 'Response history',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HistoryScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Chip(
              label: Text(_linkLabel),
              backgroundColor: _connected ? Colors.green.shade100 : Colors.red.shade100,
              avatar: Icon(
                _ble.isConnected
                    ? Icons.bluetooth_connected
                    : (_wifi.isConnected ? Icons.wifi : Icons.bluetooth_disabled),
                color: _connected ? Colors.green : Colors.red,
              ),
            ),
            const SizedBox(height: 32),
            Text(
              _connected ? '${_level.toStringAsFixed(1)} dB' : '-- dB',
              style: const TextStyle(fontSize: 64, fontWeight: FontWeight.bold),
            ),
            if (_connected) ...[
              Text(
                NoiseLevels.describe(_level),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              if (threshold != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    NoiseLevels.vsThreshold(_level, threshold),
                    style: TextStyle(
                      color: _level >= threshold ? Colors.red : Colors.grey,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            if (_alert)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'THRESHOLD EXCEEDED',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              )
            else
              const Text('Noise level normal', style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 48),
            if (!_connected)
              ElevatedButton.icon(
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Connect to device'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
