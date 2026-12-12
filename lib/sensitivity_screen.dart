// sensitivity_screen.dart
//
// Lets you change the noise level that triggers an alert. The value is sent to
// the ESP32 over Bluetooth and/or WiFi and saved on the device, so it survives
// a restart. Lower value = more sensitive (alerts at quieter sounds).

import 'dart:async';
import 'package:flutter/material.dart';
import 'ble_service.dart';
import 'noise_levels.dart';
import 'wifi_service.dart';

class SensitivityScreen extends StatefulWidget {
  const SensitivityScreen({super.key});

  @override
  State<SensitivityScreen> createState() => _SensitivityScreenState();
}

class _SensitivityScreenState extends State<SensitivityScreen> {
  static const double _min = 40;
  static const double _max = 100;

  final _ble = BleService.instance;
  final _wifi = WifiService.instance;
  final List<StreamSubscription> _subs = [];

  double _value = 65;
  double? _level;
  bool _dragging = false;

  bool get _connected => _ble.isConnected || _wifi.isConnected;

  @override
  void initState() {
    super.initState();
    _value = (_ble.threshold ?? _wifi.threshold ?? 65).clamp(_min, _max).toDouble();

    void onThreshold(double v) {
      if (!_dragging && mounted) {
        setState(() => _value = v.clamp(_min, _max).toDouble());
      }
    }

    void onLevel(double db) {
      if (mounted) setState(() => _level = db);
    }

    void refresh(bool _) {
      if (mounted) setState(() {});
    }

    _subs.addAll([
      _ble.thresholdStream.listen(onThreshold),
      _wifi.thresholdStream.listen(onThreshold),
      _ble.levelStream.listen(onLevel),
      _wifi.levelStream.listen(onLevel),
      _ble.connectionStream.listen(refresh),
      _wifi.connectionStream.listen(refresh),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _apply(double v) async {
    v = v.roundToDouble();
    setState(() {
      _value = v;
      _dragging = false;
    });

    final results = await Future.wait<bool>([
      if (_ble.isConnected) _ble.setThreshold(v),
      if (_wifi.isConnected) _wifi.setThreshold(v),
    ]);
    if (!mounted) return;

    final ok = results.any((r) => r);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Alert level set to ${v.round()} dB'
            : 'Could not reach the device. Reconnect and try again.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _connected;
    final tooLoud = _level != null && _level! >= _value;

    return Scaffold(
      appBar: AppBar(title: const Text('Sensitivity')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Text('${_value.round()} dB',
                style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold)),
          ),
          const Center(
            child: Text('Alert when the noise reaches this level',
                style: TextStyle(color: Colors.grey)),
          ),
          const SizedBox(height: 16),
          Slider(
            min: _min,
            max: _max,
            divisions: (_max - _min).round(),
            value: _value,
            label: '${_value.round()} dB',
            onChangeStart: (_) => _dragging = true,
            onChanged: connected ? (v) => setState(() => _value = v) : null,
            onChangeEnd: connected ? _apply : null,
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('More sensitive', style: TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Less sensitive', style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
          const SizedBox(height: 20),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Text('Classroom activity levels',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    'Measured averages. Each option alerts ${NoiseLevels.marginDb.toStringAsFixed(0)} dB above that activity, '
                    'so the activity itself does not trigger an alert.',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                for (final a in NoiseLevels.activities)
                  ListTile(
                    dense: true,
                    selected: _value.round() == NoiseLevels.alertFor(a.measuredDb),
                    leading: Icon(_value.round() == NoiseLevels.alertFor(a.measuredDb)
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off),
                    title: Text(a.name),
                    subtitle: Text(
                        'Measured ${a.measuredDb.toStringAsFixed(1)} dB(A)  •  alert at ${NoiseLevels.alertFor(a.measuredDb)} dB'),
                    onTap: connected ? () => _apply(NoiseLevels.alertFor(a.measuredDb).toDouble()) : null,
                  ),
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: Icon(Icons.graphic_eq, color: tooLoud ? Colors.red : Colors.grey),
              title: Text(_level == null ? 'Current level: -- dB' : 'Current level: ${_level!.toStringAsFixed(1)} dB'),
              subtitle: Text(_level == null
                  ? 'Use this to pick a level that suits your room'
                  : '${NoiseLevels.describe(_level!)}  •  ${NoiseLevels.vsThreshold(_level!, _value)}'),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            connected
                ? 'Changes are sent to the device and saved on it, so they stay after it restarts.'
                : 'Connect to the device (Bluetooth or WiFi) in Settings to change the sensitivity.',
            style: TextStyle(fontSize: 12, color: connected ? Colors.grey : Colors.orange),
          ),
        ],
      ),
    );
  }
}
