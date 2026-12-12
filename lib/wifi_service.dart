// wifi_service.dart
//
// Talks to the ESP32 over WiFi using a WebSocket (ws://<esp32-ip>:81).
// Mirrors ble_service.dart: it exposes the same kind of streams and reuses
// AlertEvent, so the home screen can listen to both channels the same way.
//
// Messages from the ESP32:
//   "L:67.3"            live level
//   "A:1:67.3:123456"   alert (1 = start, 0 = clear) : dB : ESP32 millis at detection
//   "T:123456"          reply to our clock request ("T")

import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'ble_service.dart'; // for AlertEvent

class WifiService {
  WifiService._internal();
  static final WifiService instance = WifiService._internal();

  static const int port = 81; // must match WS_PORT in the ESP32 sketch
  static const String _hostKey = 'wifi_host';

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _retryTimer;
  String? _host;
  bool _shouldReconnect = false; // true from Connect until the user taps Disconnect
  bool _connecting = false;
  bool _connected = false;

  // Clock sync (same idea as BLE): phoneEpochMs - esp32Millis.
  double _clockOffsetMs = 0;
  bool _clockSynced = false;
  Completer<int>? _clockReply;
  int _clockReplyArrivedAt = 0;

  final _levelController = StreamController<double>.broadcast();
  final _alertController = StreamController<AlertEvent>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _thresholdController = StreamController<double>.broadcast();
  double? _lastThreshold; // last alert threshold reported by the ESP32
  final _calController = StreamController<double>.broadcast();
  double? _lastCalOffset; // last dB offset reported by the ESP32

  Stream<double> get levelStream => _levelController.stream;
  Stream<AlertEvent> get alertStream => _alertController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<double> get thresholdStream => _thresholdController.stream;
  double? get threshold => _lastThreshold;
  Stream<double> get calOffsetStream => _calController.stream;
  double? get calOffset => _lastCalOffset;

  bool get isConnected => _connected;
  bool get isActive => _shouldReconnect || _connected; // connected or trying to be
  String? get host => _host;

  Future<String?> savedHost() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_hostKey);
  }

  /// Call once at app start: reconnects to the last used ESP32 address.
  Future<void> autoConnect() async {
    final saved = await savedHost();
    if (saved != null && saved.isNotEmpty && !_connected && !_shouldReconnect) {
      await connect(saved);
    }
  }

  /// Connects to the ESP32 and keeps retrying every 5 s if the link drops.
  Future<bool> connect(String host) async {
    host = host.trim();
    if (host.isEmpty) return false;

    // Switching address: drop the old link first.
    if (_host != host) {
      await _closeChannel();
    }
    _host = host;
    _shouldReconnect = true;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hostKey, host);
    return _open();
  }

  Future<void> disconnect() async {
    _shouldReconnect = false;
    _retryTimer?.cancel();
    await _closeChannel();
    _setConnected(false);
  }

  Future<void> _closeChannel() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _clockSynced = false;
    _setConnected(false);
  }

  Future<bool> _open() async {
    if (_connecting) return false;
    if (_connected) return true;
    _connecting = true;
    _retryTimer?.cancel();
    try {
      final channel = IOWebSocketChannel.connect(
        Uri.parse('ws://$_host:$port'),
        pingInterval: const Duration(seconds: 10),
        connectTimeout: const Duration(seconds: 5),
      );
      await channel.ready;
      _channel = channel;
      _sub = channel.stream.listen(
        _onMessage,
        onDone: _onClosed,
        onError: (_) => _onClosed(),
      );
      _setConnected(true);
      await _syncClock();
      return true;
    } catch (_) {
      _onClosed();
      return false;
    } finally {
      _connecting = false;
    }
  }

  void _onClosed() {
    _sub?.cancel();
    _sub = null;
    _channel = null;
    _clockSynced = false;
    _setConnected(false);
    if (_shouldReconnect) {
      _retryTimer?.cancel();
      _retryTimer = Timer(const Duration(seconds: 5), _open);
    }
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    _connectionController.add(value);
  }

  void _onMessage(dynamic data) {
    final receivedAt = DateTime.now().millisecondsSinceEpoch; // stamp first
    if (data is! String || data.length < 2) return;

    if (data.startsWith('L:')) {
      final db = double.tryParse(data.substring(2));
      if (db != null) _levelController.add(db);
    } else if (data.startsWith('A:')) {
      final parts = data.substring(2).split(':'); // active : dB : espMillis
      if (parts.length < 2) return;
      final active = parts[0] == '1';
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
    } else if (data.startsWith('S:')) {
      final v = double.tryParse(data.substring(2));
      if (v != null) {
        _lastThreshold = v;
        _thresholdController.add(v);
      }
    } else if (data.startsWith('O:')) {
      final v = double.tryParse(data.substring(2));
      if (v != null) {
        _lastCalOffset = v;
        _calController.add(v);
      }
    } else if (data.startsWith('T:')) {
      final espMs = int.tryParse(data.substring(2));
      final reply = _clockReply;
      if (espMs != null && reply != null && !reply.isCompleted) {
        _clockReplyArrivedAt = receivedAt;
        reply.complete(espMs);
      }
    }
  }

  /// Sends a new alert threshold (dB) to the ESP32. The ESP32 confirms by
  /// echoing "S:65.0", which arrives on [thresholdStream].
  Future<bool> setThreshold(double db) async {
    final channel = _channel;
    if (channel == null || !_connected) return false;
    channel.sink.add('S:${db.toStringAsFixed(1)}');
    return true;
  }

  /// Sends a new dB calibration offset to the ESP32. The ESP32 confirms by
  /// echoing "O:90.0", which arrives on [calOffsetStream].
  Future<bool> setCalOffset(double db) async {
    final channel = _channel;
    if (channel == null || !_connected) return false;
    channel.sink.add('O:${db.toStringAsFixed(1)}');
    return true;
  }

  /// Asks the ESP32 for its millis() five times and keeps the reading with the
  /// shortest round trip (the most accurate), assuming the ESP32 sampled its
  /// clock halfway through the round trip.
  Future<void> _syncClock() async {
    _clockSynced = false;
    int? bestRtt;
    double? bestOffset;

    for (var i = 0; i < 5; i++) {
      final reply = Completer<int>();
      _clockReply = reply;
      final t0 = DateTime.now().millisecondsSinceEpoch;
      _channel?.sink.add('T');
      try {
        final espMs = await reply.future.timeout(const Duration(seconds: 1));
        final t1 = _clockReplyArrivedAt;
        final rtt = t1 - t0;
        if (bestRtt == null || rtt < bestRtt) {
          bestRtt = rtt;
          bestOffset = (t0 + t1) / 2 - espMs;
        }
      } catch (_) {
        // no reply, try again
      }
    }
    _clockReply = null;

    if (bestOffset != null) {
      _clockOffsetMs = bestOffset;
      _clockSynced = true;
    }
  }
}
