/// Offline prayer times from the sun position, for a chosen method.
library;

import 'dart:math';

const waqts = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
const waqtNames = {
  'fajr': 'Fajr',
  'dhuhr': 'Dhuhr',
  'asr': 'Asr',
  'maghrib': 'Maghrib',
  'isha': 'Isha',
};
const extraPrayers = {
  'tahajjud': 'Tahajjud',
  'ishraq': 'Ishraq',
  'duha': 'Duha (Chasht)',
  'witr': 'Witr',
  'tarawih': 'Tarawih',
};

const cities = {
  'Dhaka': (23.8103, 90.4125),
  'Chattogram': (22.3569, 91.7832),
  'Sylhet': (24.8949, 91.8687),
  'Rajshahi': (24.3745, 88.6042),
  'Khulna': (22.8456, 89.5403),
  'Barishal': (22.7010, 90.3535),
  'Rangpur': (25.7439, 89.2752),
  'Mymensingh': (24.7471, 90.4203),
  'Cumilla': (23.4607, 91.1809),
  "Cox's Bazar": (21.4272, 92.0058),
};

const methods = {
  'karachi': (name: 'Karachi (18°, 18°)', fajr: 18.0, isha: 18.0, ishaMinutes: 0),
  'mwl': (name: 'Muslim World League (18°, 17°)', fajr: 18.0, isha: 17.0, ishaMinutes: 0),
  'isna': (name: 'ISNA (15°, 15°)', fajr: 15.0, isha: 15.0, ishaMinutes: 0),
  'egypt': (name: 'Egypt (19.5°, 17.5°)', fajr: 19.5, isha: 17.5, ishaMinutes: 0),
  'makkah': (name: 'Umm al-Qura (18.5°, 90 min)', fajr: 18.5, isha: 0.0, ishaMinutes: 90),
};

class PrayerTimes {
  PrayerTimes(this.times, this.sunrise);
  final Map<String, DateTime> times;
  final DateTime sunrise;
  DateTime operator [](String id) => times[id]!;
}

double _rad(double d) => d * pi / 180;
double _deg(double r) => r * 180 / pi;
double _fix(double a, double n) => a - n * (a / n).floorToDouble();

/// Sun declination (degrees) and equation of time (hours).
(double, double) _sun(double jd) {
  final d = jd - 2451545.0;
  final g = _rad(_fix(357.529 + 0.98560028 * d, 360));
  final q = _fix(280.459 + 0.98564736 * d, 360);
  final l = _rad(_fix(q + 1.915 * sin(g) + 0.020 * sin(2 * g), 360));
  final e = _rad(23.439 - 0.00000036 * d);
  final ra = _fix(_deg(atan2(cos(e) * sin(l), cos(l))) / 15, 24);
  return (_deg(asin(sin(e) * sin(l))), q / 15 - ra);
}

PrayerTimes prayerTimesFor(
  DateTime day, {
  required double lat,
  required double lng,
  bool hanafiAsr = true,
  String method = 'karachi',
  Map<String, int> adjust = const {},
  double? utcOffsetHours,
}) {
  final m = methods[method] ?? methods['karachi']!;
  final tz = utcOffsetHours ??
      DateTime(day.year, day.month, day.day, 12).timeZoneOffset.inMinutes / 60;
  final jd =
      DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch /
              86400000 +
          2440587.5 -
          lng / 360;

  double noon(double t) => _fix(12 - _sun(jd + t / 24).$2, 24);

  double atAngle(double angle, double t, {bool before = false}) {
    final decl = _rad(_sun(jd + t / 24).$1);
    final la = _rad(lat);
    final c = (-sin(_rad(angle)) - sin(decl) * sin(la)) / (cos(decl) * cos(la));
    final h = _deg(acos(c.clamp(-1.0, 1.0).toDouble())) / 15;
    return noon(t) + (before ? -h : h);
  }

  final asrDecl = _sun(jd + 15 / 24).$1;
  final asrAngle =
      -_deg(atan(1 / ((hanafiAsr ? 2 : 1) + tan(_rad((lat - asrDecl).abs())))));

  DateTime at(double hours, [String? id]) => DateTime(day.year, day.month,
      day.day, 0, ((hours + tz - lng / 15) * 60).round() + (adjust[id] ?? 0));

  return PrayerTimes({
    'fajr': at(atAngle(m.fajr, 5, before: true), 'fajr'),
    // One minute after the sun's highest point.
    'dhuhr': at(noon(12) + 1 / 60, 'dhuhr'),
    'asr': at(atAngle(asrAngle, 15), 'asr'),
    'maghrib': at(atAngle(0.833, 18), 'maghrib'),
    'isha': at(m.ishaMinutes > 0 ? atAngle(0.833, 18) + m.ishaMinutes / 60 : atAngle(m.isha, 18), 'isha'),
  }, at(atAngle(0.833, 6, before: true)));
}
