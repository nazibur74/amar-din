/// Prayer marks, prayer insights and fasting.
library;

import 'prayer_times.dart';
import 'store.dart';
import 'util.dart';

const prayerMarks = {
  'prayed': 'Prayed',
  'jamaat': 'Jamaat',
  'qaza': 'Qaza',
  'missed': 'Missed',
  'excused': 'Excused',
};
const countsAsPrayed = {'prayed', 'jamaat', 'qaza'};

const fastTypes = {'ramadan': 'Ramadan', 'nafl': 'Nafl', 'qaza': 'Qaza'};
const fastStates = {
  'done': 'Completed',
  'missed': 'Missed',
  'excused': 'Excused',
};

class PrayerStats {
  int due = 0; // excused waqts are left out
  int prayed = 0;
  int jamaat = 0;
  int qaza = 0;
  int excused = 0;
  final perWaqt = {for (final w in waqts) w: 0};
  final extras = <String, int>{};
  double get percent => due == 0 ? 0 : prayed / due;
}

extension Namaz on Store {
  PrayerTimes timesOn(DateTime day) {
    final t = prayerTimesFor(day,
        lat: setting<double>('lat'),
        lng: setting<double>('lng'),
        method: setting<String>('method'),
        hanafiAsr: setting<bool>('hanafi'),
        adjust: intMap('adjust'));
    final own = intMap('manual');
    if (!setting<bool>('useManual')) return t;
    return PrayerTimes({
      for (final w in waqts)
        w: own[w] == null
            ? t[w]
            : DateTime(day.year, day.month, day.day, 0, own[w]!)
    }, t.sunrise);
  }

  /// The next waqt, looking into tomorrow after Isha.
  (String, DateTime) nextWaqt(DateTime now) {
    for (final day in [dateOnly(now), addDays(now, 1)]) {
      final t = timesOn(day);
      for (final w in waqts) {
        if (t[w].isAfter(now)) return (w, t[w]);
      }
    }
    return ('fajr', now); // not reachable
  }

  /// Start of the last third of the night that ends with this day's Fajr.
  DateTime tahajjudStart(DateTime day) {
    final sunset = timesOn(addDays(day, -1))['maghrib'];
    final fajr = timesOn(day)['fajr'];
    return fajr.subtract(fajr.difference(sunset) ~/ 3);
  }

  String? prayerMark(DateTime d, String id) {
    final m = get('prayer', dayKey(d))?.v[id];
    return m is String ? m : null;
  }

  void markPrayer(DateTime d, String id, String? mark) {
    final v = {...?get('prayer', dayKey(d))?.v};
    if (mark == null) {
      v.remove(id);
    } else {
      v[id] = mark;
    }
    put('prayer', dayKey(d), v);
  }

  int prayedOn(DateTime d) =>
      waqts.where((w) => countsAsPrayed.contains(prayerMark(d, w))).length;

  /// First day that counts in insights: first use, or an earlier marked day.
  DateTime get firstDay => cache.putIfAbsent('firstDay', () {
        var first = get('settings', 'app')?.s('startDate') ?? '';
        if (first.isEmpty) first = dayKey(DateTime.now());
        for (final r in all('prayer')) {
          if (r.v.isNotEmpty && r.id.compareTo(first) < 0) first = r.id;
        }
        return DateTime.parse(first);
      }) as DateTime;

  /// Counts waqts between two days. A waqt that has not started yet is not
  /// counted as missed.
  PrayerStats prayerStats(DateTime from, DateTime to, DateTime now) {
    final s = PrayerStats();
    final today = dateOnly(now);
    var d = from.isBefore(firstDay) ? firstDay : from;
    final end = to.isAfter(today) ? today : to;
    while (!d.isAfter(end)) {
      final times = d == today ? timesOn(d) : null;
      for (final w in waqts) {
        final mark = prayerMark(d, w);
        if (mark == 'excused') {
          s.excused++;
          continue;
        }
        if (mark != null || times == null || !times[w].isAfter(now)) s.due++;
        if (countsAsPrayed.contains(mark)) {
          s.prayed++;
          s.perWaqt[w] = s.perWaqt[w]! + 1;
          if (mark == 'jamaat') s.jamaat++;
          if (mark == 'qaza') s.qaza++;
        }
      }
      for (final e in extraPrayers.keys) {
        if (prayerMark(d, e) != null) s.extras[e] = (s.extras[e] ?? 0) + 1;
      }
      d = addDays(d, 1);
    }
    return s;
  }

  /// Days in a row with all five prayed. Today only adds to it, and fully
  /// excused days are passed over.
  int prayerStreak(DateTime now) {
    final today = dateOnly(now);
    var d = today;
    var n = 0;
    while (!d.isBefore(firstDay)) {
      final excused =
          waqts.where((w) => prayerMark(d, w) == 'excused').length;
      final prayed = prayedOn(d);
      if (prayed + excused == 5) {
        if (prayed > 0) n++;
      } else if (d != today) {
        break;
      }
      d = addDays(d, -1);
    }
    return n;
  }

  // ---------- fasting ----------

  /// The Ramadan that is on, else the next one, else the latest one.
  Rec? ramadanFor(DateTime day) {
    final list = all('ramadan').toList()
      ..sort((a, b) => a.s('start').compareTo(b.s('start')));
    for (final r in list) {
      if (dateOnly(day).isBefore(addDays(r.at('start'), r.i('days')))) return r;
    }
    return list.isEmpty ? null : list.last;
  }

  bool isRamadan(DateTime d) {
    final day = dateOnly(d);
    return all('ramadan').any((r) =>
        !day.isBefore(r.at('start')) &&
        day.isBefore(addDays(r.at('start'), r.i('days'))));
  }

  /// Used for reminders: every Ramadan day counts unless marked otherwise.
  bool isFasting(DateTime d) {
    final f = get('fast', dayKey(d));
    return f == null ? isRamadan(d) : f.s('state') == 'done';
  }

  void markFast(DateTime d, String type, String state) =>
      put('fast', dayKey(d), {'type': type, 'state': state});

  int fasts(String type, String state, bool Function(String day) where) =>
      all('fast')
          .where((f) =>
              f.s('type') == type && f.s('state') == state && where(f.id))
          .length;
}
