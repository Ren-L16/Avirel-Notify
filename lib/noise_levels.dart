// noise_levels.dart
//
// One place for the classroom noise levels measured in the room, plus helpers
// that turn a dB reading into plain words ("Teacher-student interaction") and
// say where it sits compared with the alert level.
//
// Used by the home screen, the alert notification and the Sensitivity screen,
// so changing the numbers here updates all three.

import 'ble_service.dart';
import 'wifi_service.dart';

class NoiseActivity {
  final String name;
  final double measuredDb; // average measured level, dB(A)
  const NoiseActivity(this.name, this.measuredDb);
}

class NoiseLevels {
  NoiseLevels._();

  /// Average levels measured in the classroom, quietest first.
  static const List<NoiseActivity> activities = [
    NoiseActivity('Silent work', 55.48),
    NoiseActivity('Teacher-student interaction', 65.13),
    NoiseActivity('Group work', 67.44),
    NoiseActivity('Break time', 69.34),
  ];

  /// How far above an activity's level its alert preset triggers, so the
  /// activity itself does not set the alert off.
  static const double marginDb = 3;

  /// Alert level (whole dB) for a preset built from a measured level.
  static int alertFor(double measuredDb) =>
      (measuredDb + marginDb).round().clamp(40, 100).toInt();

  /// The alert level currently set on the ESP32, if the app knows it.
  static double? get threshold =>
      BleService.instance.threshold ?? WifiService.instance.threshold;

  /// Names the activity whose measured level is closest to [db].
  /// Example: 65 dB -> "Teacher-student interaction".
  static String describe(double db) {
    for (var i = 0; i < activities.length - 1; i++) {
      final midpoint = (activities[i].measuredDb + activities[i + 1].measuredDb) / 2;
      if (db < midpoint) return activities[i].name;
    }
    final last = activities.last;
    return db <= last.measuredDb + marginDb ? last.name : 'Louder than break time';
  }

  /// Where [db] sits compared with the alert level, in words.
  /// Example: "2.4 dB above the 65 dB alert level".
  static String vsThreshold(double db, double threshold) {
    final diff = db - threshold;
    final amount = diff.abs().toStringAsFixed(1);
    final alert = _fmt(threshold);
    if (diff.abs() < 0.05) return 'Right at the $alert dB alert level';
    return diff > 0
        ? '$amount dB above the $alert dB alert level'
        : '$amount dB below the $alert dB alert level';
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
