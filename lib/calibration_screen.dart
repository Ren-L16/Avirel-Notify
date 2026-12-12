// calibration_screen.dart
//
// Lets you change the dB offset (CAL_DB_OFFSET) used by the ESP32 to turn the
// microphone signal into decibels. Raising it makes every reading higher,
// lowering it makes every reading lower. The value is sent to the ESP32 over
// Bluetooth and/or WiFi and saved on the device.

import 'dart:async';
import 'package:flutter/material.dart';
import 'ble_service.dart';
import 'wifi_service.dart';

class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  static const double _min = 60;
  static const double _max = 120;

  final _ble = BleService.instance;
  final _wifi = WifiService.instance;
  final List<StreamSubscription> _subs = [];

  double _offset = 90;
  double? _level;
  bool _dragging = false;

  bool get _connected => _ble.isConnected || _wifi.isConnected;

  @override
  void initState() {
    super.initState();
    _offset = (_ble.calOffset ?? _wifi.calOffset ?? 90).clamp(_min, _max).toDouble();

    void onOffset(double v) {
      if (!_dragging && mounted) {
        setState(() => _offset = v.clamp(_min, _max).toDouble());
      }
    }

    void onLevel(double db) {
      if (mounted) setState(() => _level = db);
    }

    void refresh(bool _) {
      if (mounted) setState(() {});
    }

    _subs.addAll([
      _ble.calOffsetStream.listen(onOffset),
      _wifi.calOffsetStream.listen(onOffset),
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
    v = (v.clamp(_min, _max) * 2).roundToDouble() / 2; // snap to 0.5 dB
    setState(() {
      _offset = v;
      _dragging = false;
    });

    final results = await Future.wait<bool>([
      if (_ble.isConnected) _ble.setCalOffset(v),
      if (_wifi.isConnected) _wifi.setCalOffset(v),
    ]);
    if (!mounted) return;

    final ok = results.any((r) => r);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Offset set to ${v.toStringAsFixed(1)} dB'
            : 'Could not reach the device. Reconnect and try again.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _connected;

    return Scaffold(
      appBar: AppBar(title: const Text('Calibration')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.graphic_eq),
              title: Text(
                _level == null ? 'Current level: -- dB' : 'Current level: ${_level!.toStringAsFixed(1)} dB',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              subtitle: const Text('Compare this with your reference meter or phone app'),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text('${_offset.toStringAsFixed(1)} dB',
                style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold)),
          ),
          const Center(
            child: Text('dB offset', style: TextStyle(color: Colors.grey)),
          ),
          const SizedBox(height: 8),
          Slider(
            min: _min,
            max: _max,
            divisions: ((_max - _min) * 2).round(),
            value: _offset,
            label: '${_offset.toStringAsFixed(1)} dB',
            onChangeStart: (_) => _dragging = true,
            onChanged: connected ? (v) => setState(() => _offset = v) : null,
            onChangeEnd: connected ? _apply : null,
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Readings lower', style: TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Readings higher', style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final step in const [-1.0, -0.5, 0.5, 1.0])
                ActionChip(
                  label: Text(step > 0 ? '+${step.toStringAsFixed(1)}' : step.toStringAsFixed(1)),
                  onPressed: connected ? () => _apply(_offset + step) : null,
                ),
            ],
          ),
          const SizedBox(height: 24),
          const Text('How to calibrate', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            '1. Put a sound level meter (or a phone sound meter app) next to the microphone.\n'
            '2. Use a steady sound, such as a quiet room or a constant tone.\n'
            '3. If the app reads higher than the meter, lower the offset. If it reads lower, raise it.\n'
            '4. Each 1 dB of offset moves the readings by about 1 dB (slightly more for loud sounds).',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          Text(
            connected
                ? 'Changes are sent to the device and saved on it, so they stay after it restarts.'
                : 'Connect to the device (Bluetooth or WiFi) in Settings to change the offset.',
            style: TextStyle(fontSize: 12, color: connected ? Colors.grey : Colors.orange),
          ),
        ],
      ),
    );
  }
}
