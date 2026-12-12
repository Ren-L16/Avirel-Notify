// ble_service.dart
//
// Handles all Bluetooth Low Energy communication with the ESP32.
// UUIDs below MUST match the ones in the ESP32 sketch (noise_monitor.ino).

import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// An alert from the ESP32. The dB value and detection time travel inside the
/// alert message itself, so nothing has to be paired up with other messages.
class AlertEvent {
  final bool active;
  final double db;
  final int detectedAtMs;  // phone-clock time (epoch ms) the ESP32 detected the noise
  final int receivedAtMs;  // phone-clock time this alert arrived over Bluetooth
  final bool clockSynced;  // false = detectedAtMs is just receivedAtMs (approximation)
  const AlertEvent({
    required this.active,
    required this.db,
    required this.detectedAtMs,
    required this.receivedAtMs,
    required this.clockSynced,
  });
}

class BleService {
  BleService._internal();
  static final BleService instance = BleService._internal();

  // Must match the ESP32 sketch exactly.
  static final Guid serviceUuid = Guid("6e400001-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid levelCharUuid = Guid("6e400002-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid alertCharUuid = Guid("6e400003-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid clockCharUuid = Guid("6e400004-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid thresholdCharUuid = Guid("6e400005-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid calCharUuid = Guid("6e400006-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid wifiCredCharUuid = Guid("6e400007-b5a3-f393-e0a9-e50e24dcca9e");
  static final Guid wifiStatusCharUuid = Guid("6e400008-b5a3-f393-e0a9-e50e24dcca9e");
  static const String deviceName = "Avirel Notify";

  BluetoothDevice? _device;
  BluetoothCharacteristic? _levelChar;
  BluetoothCharacteristic? _alertChar;
  BluetoothCharacteristic? _clockChar;
  BluetoothCharacteristic? _thresholdChar;
  double? _lastThreshold; // last alert threshold reported by the ESP32
  double? get threshold => _lastThreshold;

  BluetoothCharacteristic? _calChar;
  double? _lastCalOffset; // last dB offset reported by the ESP32
  double? get calOffset => _lastCalOffset;

  BluetoothCharacteristic? _wifiCredChar;
  BluetoothCharacteristic? _wifiStatusChar;
  // none | connecting | ip:<address> | failed  (reported by the ESP32)
  String _wifiStatus = 'none';
  String get wifiStatus => _wifiStatus;

  // phoneEpochMs - esp32Millis, measured at connect time.
  double _clockOffsetMs = 0;
  bool _clockSynced = false;
  bool get clockSynced => _clockSynced;

  final _levelController = StreamController<double>.broadcast();
  final _alertController = StreamController<AlertEvent>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _thresholdController = StreamController<double>.broadcast();
  final _calController = StreamController<double>.broadcast();
  final _wifiStatusController = StreamController<String>.broadcast();

  Stream<double> get levelStream => _levelController.stream;
  Stream<AlertEvent> get alertStream => _alertController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<double> get thresholdStream => _thresholdController.stream;
  Stream<double> get calOffsetStream => _calController.stream;
  Stream<String> get wifiStatusStream => _wifiStatusController.stream;

  bool get isConnected => _device != null;
  String? get connectedDeviceId => _device?.remoteId.str;

  /// Scans for nearby devices for [timeout] and returns ones matching our name.
  Stream<List<ScanResult>> scanForDevices({Duration timeout = const Duration(seconds: 6)}) {
    FlutterBluePlus.startScan(timeout: timeout);
    return FlutterBluePlus.scanResults.map(
      (results) => results.where((r) => r.device.platformName == deviceName || r.advertisementData.advName == deviceName).toList(),
    );
  }

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  /// Learns how the ESP32's millis() relates to the phone's clock.
  /// Reads the ESP32 clock several times and keeps the reading with the
  /// shortest round trip (the most accurate one), assuming the ESP32 sampled
  /// its clock halfway through the round trip.
  Future<void> _syncClock() async {
    _clockSynced = false;
    final c = _clockChar;
    if (c == null) return;

    int? bestRtt;
    double? bestOffset;
    for (var i = 0; i < 5; i++) {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final value = await c.read();
        final t1 = DateTime.now().millisecondsSinceEpoch;
        final espMs = int.tryParse(utf8.decode(value));
        if (espMs == null) continue;
        final rtt = t1 - t0;
        if (bestRtt == null || rtt < bestRtt) {
          bestRtt = rtt;
          bestOffset = (t0 + t1) / 2 - espMs;
        }
      } catch (_) {
        // try again
      }
    }
    if (bestOffset != null) {
      _clockOffsetMs = bestOffset;
      _clockSynced = true;
    }
  }

  /// Reads the alert threshold currently stored on the ESP32.
  Future<void> _readThreshold() async {
    final c = _thresholdChar;
    if (c == null) return;
    try {
      final value = await c.read();
      final v = double.tryParse(utf8.decode(value));
      if (v != null) {
        _lastThreshold = v;
        _thresholdController.add(v);
      }
    } catch (_) {}
  }

  /// Reads the dB calibration offset currently stored on the ESP32.
  Future<void> _readCalOffset() async {
    final c = _calChar;
    if (c == null) return;
    try {
      final value = await c.read();
      final v = double.tryParse(utf8.decode(value));
      if (v != null) {
        _lastCalOffset = v;
        _calController.add(v);
      }
    } catch (_) {}
  }

  /// Sends a new dB calibration offset to the ESP32 over Bluetooth.
  Future<bool> setCalOffset(double db) async {
    final c = _calChar;
    if (c == null) return false;
    try {
      await c.write(utf8.encode(db.toStringAsFixed(1)));
      _lastCalOffset = db;
      _calController.add(db);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _setWifiStatus(String s) {
    _wifiStatus = s;
    _wifiStatusController.add(s);
  }

  /// After sending WiFi details, keeps reading the status for up to 30 s until
  /// the ESP32 reports an address or a failure (does not rely on notifications).
  Future<void> _pollWifiStatus() async {
    for (var i = 0; i < 30; i++) {
      await Future.delayed(const Duration(seconds: 1));
      await _readWifiStatus();
      if (_wifiStatus.startsWith('ip:') || _wifiStatus == 'failed') break;
    }
  }

  /// Reads the WiFi status now (used by the WiFi screen when it opens).
  Future<void> refreshWifiStatus() => _readWifiStatus();

  /// Reads the WiFi status currently reported by the ESP32.
  Future<void> _readWifiStatus() async {
    final c = _wifiStatusChar;
    if (c == null) return;
    try {
      _setWifiStatus(utf8.decode(await c.read()));
    } catch (_) {}
  }

  /// Sends the WiFi name and password to the ESP32. It saves them, joins the
  /// network, and reports progress on [wifiStatusStream]
  /// (connecting, then "ip:" followed by the address, or failed).
  Future<bool> sendWifiCredentials(String ssid, String password) async {
    final c = _wifiCredChar;
    if (c == null) return false;
    try {
      await c.write(utf8.encode('$ssid\n$password'), allowLongWrite: true);
      unawaited(_pollWifiStatus());
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Tells the ESP32 to forget its saved WiFi network.
  Future<bool> forgetWifi() => sendWifiCredentials('', '');

  /// Sends a new alert threshold (dB) to the ESP32 over Bluetooth.
  Future<bool> setThreshold(double db) async {
    final c = _thresholdChar;
    if (c == null) return false;
    try {
      await c.write(utf8.encode(db.toStringAsFixed(1)));
      _lastThreshold = db;
      _thresholdController.add(db);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> connect(BluetoothDevice device) async {
    try {
      await device.connect(timeout: const Duration(seconds: 10));
      _device = device;

      device.connectionState.listen((state) {
        final connected = state == BluetoothConnectionState.connected;
        _connectionController.add(connected);
        if (!connected) {
          _device = null;
          _levelChar = null;
          _alertChar = null;
          _clockChar = null;
          _thresholdChar = null;
          _calChar = null;
          _wifiCredChar = null;
          _wifiStatusChar = null;
          _clockSynced = false;
        }
      });

      // Android caches the list of services. Clear it so the new clock
      // characteristic is seen after re-flashing the ESP32 (no-op on iOS).
      try { await device.clearGattCache(); } catch (_) {}

      final services = await device.discoverServices();
      for (final service in services) {
        if (service.uuid == serviceUuid) {
          for (final c in service.characteristics) {
            if (c.uuid == levelCharUuid) {
              _levelChar = c;
              await c.setNotifyValue(true);
              c.onValueReceived.listen((value) {
                final text = utf8.decode(value);
                final db = double.tryParse(text);
                if (db != null) _levelController.add(db);
              });
            } else if (c.uuid == alertCharUuid) {
              _alertChar = c;
              await c.setNotifyValue(true);
              c.onValueReceived.listen((value) {
                // Stamp the arrival time first, before any other work.
                final receivedAt = DateTime.now().millisecondsSinceEpoch;

                // Format: "1:67.3:123456"  (active : dB : ESP32 millis at detection)
                final parts = utf8.decode(value).split(':');
                if (parts.length < 2) return;
                final active = parts[0] == "1";
                final db = double.tryParse(parts[1]) ?? 0;

                var detectedAt = receivedAt;
                var synced = false;
                if (parts.length >= 3 && _clockSynced) {
                  final espMs = int.tryParse(parts[2]);
                  if (espMs != null) {
                    detectedAt = (espMs + _clockOffsetMs).round();
                    synced = true;
                  }
                }

                _alertController.add(AlertEvent(
                  active: active,
                  db: db,
                  detectedAtMs: detectedAt,
                  receivedAtMs: receivedAt,
                  clockSynced: synced,
                ));
              });
            } else if (c.uuid == clockCharUuid) {
              _clockChar = c;
            } else if (c.uuid == thresholdCharUuid) {
              _thresholdChar = c;
            } else if (c.uuid == calCharUuid) {
              _calChar = c;
            } else if (c.uuid == wifiCredCharUuid) {
              _wifiCredChar = c;
            } else if (c.uuid == wifiStatusCharUuid) {
              _wifiStatusChar = c;
              await c.setNotifyValue(true);
              c.onValueReceived.listen((value) => _setWifiStatus(utf8.decode(value)));
            }
          }
        }
      }

      await _syncClock();
      await _readThreshold();
      await _readCalOffset();
      await _readWifiStatus();

      _connectionController.add(true);
      return _levelChar != null && _alertChar != null;
    } catch (e) {
      _connectionController.add(false);
      return false;
    }
  }

  Future<void> disconnect() async {
    await _device?.disconnect();
    _device = null;
    _levelChar = null;
    _alertChar = null;
    _clockChar = null;
    _thresholdChar = null;
    _calChar = null;
    _wifiCredChar = null;
    _wifiStatusChar = null;
    _clockSynced = false;
    _connectionController.add(false);
  }
}
