/// Works out every notification for the next 30 days. Reminders.kt shows them
/// at the right time, even when the app is locked or closed.
library;

import 'dart:convert';

import 'health.dart';
import 'money.dart';
import 'namaz.dart';
import 'native.dart';
import 'prayer_times.dart';
import 'store.dart';
import 'util.dart';
import 'lang.dart';

class Reminder {
  Reminder(this.at, this.id, this.title, this.body, {this.exact = false});
  final DateTime at;
  final int id; // same id replaces the older notification of that kind
  final String title;
  final String body;

  /// Exact moments (prayers) stay put when the timezone changes. The others
  /// follow the clock on the wall.
  final bool exact;

  Map<String, dynamic> toJson() => {
        if (exact)
          't': at.millisecondsSinceEpoch
        else
          'l': at.toIso8601String().substring(0, 16),
        'id': id,
        'title': title,
        'body': body,
      };
}

List<Reminder> buildReminders(Store s, DateTime now, {int days = 30}) {
  final out = <Reminder>[];
  final today = dateOnly(now);
  bool on(String k) => s.setting<bool>('r_$k');
  final waterTimes = s.waterTimes;
  final workouts = s.exercises.map((e) => tr(e.s('name'))).join(', ');

  for (var i = 0; i < days; i++) {
    final day = addDays(today, i);
    final isToday = i == 0;
    final times = s.timesOn(day);
    final fasting = s.isFasting(day);
    DateTime at(int minutes) =>
        DateTime(day.year, day.month, day.day, 0, minutes);

    if (on('water') &&
        !(isToday && s.waterOn(day) >= s.setting<int>('waterGoal'))) {
      for (final m in waterTimes) {
        final t = at(m);
        // Quiet between Fajr and Maghrib on a fasting day.
        if (fasting &&
            !t.isBefore(times['fajr']) &&
            t.isBefore(times['maghrib'])) {
          continue;
        }
        out.add(Reminder(t, 1, tr('Time to drink water 💧'),
            tr('Have a glass now and tap to log it.')));
      }
    }
    if (on('workout') &&
        workouts.isNotEmpty &&
        !(isToday && s.exercisesDone(day) == s.exercises.length)) {
      out.add(Reminder(
          at(s.setting<int>('workoutTime')),
          2,
          tr('Workout time 💪'),
          fasting
              ? tr('You are fasting, so keep it light or train after iftar.')
              : workouts));
    }
    if (on('walk') &&
        !(isToday && s.stepsOn(day) >= s.setting<int>('stepGoal'))) {
      out.add(Reminder(at(s.setting<int>('walkTime')), 3, tr('Go for a walk 🚶'),
          tr('Your goal today is {0} steps.', [s.setting<int>('stepGoal')])));
    }
    if (on('prayer')) {
      for (final w in waqts) {
        if (w == 'maghrib' && fasting && on('fast')) continue;
        if (isToday && s.prayerMark(day, w) != null) continue;
        out.add(Reminder(times[w], 4, tr('{0} time 🕌', [tr(waqtNames[w]!)]),
            tr('{0} has started. Mark it after you pray.', [tr(waqtNames[w]!)]),
            exact: true));
      }
    }
    if (on('fast') && fasting) {
      out.add(Reminder(
          times['fajr'].subtract(const Duration(minutes: 45)),
          5,
          tr('Sehri time 🌙'),
          tr('Sehri ends at {0}. Drink some water too.',
              [fmtTime(times['fajr'])]),
          exact: true));
      out.add(Reminder(times['maghrib'], 5, tr('Iftar time 🌙'),
          tr('Maghrib has started. Break your fast.'),
          exact: true));
    }
    if (on('tahajjud')) {
      out.add(Reminder(s.tahajjudStart(day), 6, tr('Tahajjud time ✨'),
          tr('The last third of the night has started.'),
          exact: true));
    }
    if (on('bill')) {
      final due = addDays(day, 2);
      for (final b in s.all('bill')) {
        if (s.billDate(b, due) == due && !s.billPaid(b, due)) {
          out.add(Reminder(at(9 * 60), 7, tr('{0} bill', [b.s('name')]),
              tr('Due on {0}.', [fmtDate(due)])));
        }
      }
    }
  }
  return out.where((r) => r.at.isAfter(now)).toList()
    ..sort((a, b) => a.at.compareTo(b.at));
}

Future<void> syncReminders() => Native.tryCall<bool>('setReminders', {
      'events': jsonEncode(buildReminders(store, DateTime.now())),
      'private': store.setting<bool>('privateNotifications'),
    });
