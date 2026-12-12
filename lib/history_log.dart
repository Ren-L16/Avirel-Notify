// history_log.dart
//
// Stores one entry per noise alert so you can compare when the ESP32 detected
// the noise with when the phone delivered the notification.
//
// All three timestamps are in PHONE clock time (milliseconds since epoch):
//   detectedAtMs  - when the ESP32 detected the noise (converted to phone time
//                   using the clock sync done in ble_service.dart)
//   receivedAtMs  - when the BLE alert message arrived on the phone
//   notifiedAtMs  - when the phone finished posting the notification

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LogEntry {
  final double db;
  final int detectedAtMs;
  final int receivedAtMs;
  final int notifiedAtMs;
  final bool synced; // false = ESP32 clock couldn't be synced, times are approximate

  const LogEntry({
    required this.db,
    required this.detectedAtMs,
    required this.receivedAtMs,
    required this.notifiedAtMs,
    required this.synced,
  });

  int get bleDelayMs => receivedAtMs - detectedAtMs;   // ESP32 -> phone (Bluetooth)
  int get notifyDelayMs => notifiedAtMs - receivedAtMs; // phone processing + posting
  int get totalMs => notifiedAtMs - detectedAtMs;       // full response time

  Map<String, dynamic> toJson() => {
        'db': db,
        'detected': detectedAtMs,
        'received': receivedAtMs,
        'notified': notifiedAtMs,
        'synced': synced,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        db: (j['db'] as num).toDouble(),
        detectedAtMs: j['detected'] as int,
        receivedAtMs: j['received'] as int,
        notifiedAtMs: j['notified'] as int,
        synced: j['synced'] as bool? ?? false,
      );
}

class HistoryLog extends ChangeNotifier {
  HistoryLog._();
  static final HistoryLog instance = HistoryLog._();

  static const _storageKey = 'history_log_v1';
  static const _maxEntries = 500;

  final List<LogEntry> _entries = []; // newest first
  List<LogEntry> get entries => List.unmodifiable(_entries);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      _entries
        ..clear()
        ..addAll(list.map((e) => LogEntry.fromJson(e as Map<String, dynamic>)));
      notifyListeners();
    } catch (_) {
      // Corrupt or missing data: start with an empty log.
    }
  }

  Future<void> add(LogEntry entry) async {
    _entries.insert(0, entry);
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    notifyListeners();
    await _save();
  }

  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _storageKey, jsonEncode(_entries.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }

  /// CSV text you can paste into Excel / Google Sheets.
  String toCsv() {
    String iso(int ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String();
    final b = StringBuffer(
        'detected,received,notified,db,ble_ms,notify_ms,total_ms,clock_synced\n');
    for (final e in _entries.reversed) {
      b.writeln('${iso(e.detectedAtMs)},${iso(e.receivedAtMs)},'
          '${iso(e.notifiedAtMs)},${e.db.toStringAsFixed(1)},'
          '${e.bleDelayMs},${e.notifyDelayMs},${e.totalMs},${e.synced}');
    }
    return b.toString();
  }
}
