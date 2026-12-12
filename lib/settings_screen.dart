// settings_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'ble_service.dart';
import 'calibration_screen.dart';
import 'sensitivity_screen.dart';
import 'wifi_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _ble = BleService.instance;
  List<ScanResult> _results = [];
  bool _scanning = false;
  String? _connectingId;

  void _startScan() {
    setState(() {
      _results = [];
      _scanning = true;
    });

    _ble.scanForDevices().listen((results) {
      if (mounted) setState(() => _results = results);
    });

    Future.delayed(const Duration(seconds: 6), () {
      if (mounted) setState(() => _scanning = false);
    });
  }

  Future<void> _connect(ScanResult result) async {
    setState(() => _connectingId = result.device.remoteId.str);
    final ok = await _ble.connect(result.device);
    if (mounted) {
      setState(() => _connectingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? 'Connected to ${result.device.platformName}' : 'Could not connect')),
      );
      if (ok) Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _ble.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.wifi),
            title: const Text('WiFi'),
            subtitle: const Text('Connect to the device over your WiFi network'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const WifiScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Sensitivity'),
            subtitle: const Text('Set the noise level that triggers an alert'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SensitivityScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.straighten),
            title: const Text('Calibration'),
            subtitle: const Text('Adjust the dB offset to match a reference meter'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CalibrationScreen()),
            ),
          ),
          const Divider(),
          ListTile(
            title: const Text('Device connection'),
            subtitle: Text(_ble.isConnected ? 'Connected (${_ble.connectedDeviceId})' : 'Not connected'),
            trailing: _ble.isConnected
                ? TextButton(
                    onPressed: () async {
                      await _ble.disconnect();
                      setState(() {});
                    },
                    child: const Text('Disconnect'),
                  )
                : null,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: ElevatedButton.icon(
              icon: _scanning
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.search),
              label: Text(_scanning ? 'Scanning...' : 'Scan for devices'),
              onPressed: _scanning ? null : _startScan,
            ),
          ),
          Expanded(
            child: _results.isEmpty
                ? Center(
                    child: Text(
                      _scanning ? 'Looking for "Avirel Notify"...' : 'No devices found yet. Tap scan.',
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final r = _results[i];
                      final id = r.device.remoteId.str;
                      return ListTile(
                        leading: const Icon(Icons.sensors),
                        title: Text(r.device.platformName.isEmpty ? 'Unknown device' : r.device.platformName),
                        subtitle: Text(id),
                        trailing: _connectingId == id
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : ElevatedButton(
                                onPressed: () => _connect(r),
                                child: const Text('Connect'),
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
