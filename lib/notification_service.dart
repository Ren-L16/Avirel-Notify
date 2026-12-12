// notification_service.dart
//
// Wraps flutter_local_notifications so the rest of the app can just call
// NotificationService.instance.showAlert(level).

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'noise_levels.dart';

class NotificationService {
  NotificationService._internal();
  static final NotificationService instance = NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings();
    const settings = InitializationSettings(android: androidSettings, iOS: iosSettings);

    await _plugin.initialize(settings);

    // Android 13+ requires runtime notification permission.
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<void> showAlert(double dbLevel) async {
    // e.g. "67.4 dB • Group work" + "2.4 dB above the 65 dB alert level"
    final threshold = NoiseLevels.threshold;
    final lines = StringBuffer('${dbLevel.toStringAsFixed(1)} dB • ${NoiseLevels.describe(dbLevel)}');
    if (threshold != null) {
      lines.write('\n${NoiseLevels.vsThreshold(dbLevel, threshold)}');
    }
    final text = lines.toString();

    final androidDetails = AndroidNotificationDetails(
      'noise_alerts',
      'Noise Alerts',
      channelDescription: 'Alerts when classroom noise exceeds the threshold',
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(text), // shows both lines when expanded
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(android: androidDetails, iOS: iosDetails);

    await _plugin.show(
      0,
      'Classroom noise threshold exceeded',
      text,
      details,
    );
  }
}
