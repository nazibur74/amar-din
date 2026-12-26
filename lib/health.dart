/// Steps, water, workouts, sleep, weight and recovery.
library;

import 'dart:math';

import 'store.dart';
import 'util.dart';
import 'lang.dart';

const healthTips = [
  'Drink a glass of water soon after you wake up.',
  'Warm up for five minutes before you run or do push-ups.',
  'Keep your back straight in a push-up. Use your knees if it is too hard.',
  'Bend your knees in sit-ups and do not pull on your neck.',
  'Sitting for long? Stand up and walk a little every hour.',
  'Raise your goals slowly, about 10% a week.',
  'Most adults need at least seven hours of sleep.',
  'Add vegetables or fruit to every main meal.',
  'Cut down on sugary drinks. Water or plain tea is a better habit.',
  'Take a short walk after dinner.',
  'Take a rest day when your muscles are sore.',
  'Stop if you feel chest pain, dizziness or sharp pain, and see a doctor.',
  'If a doctor has told you to limit water, follow that and lower your goal.',
  'On fasting days, spread your water between iftar and sehri.',
];

const stepSources = {
  'phone': 'Phone step counter',
  'hc': 'Health Connect',
  'manual': 'Entered by hand',
};

extension Health on Store {
  int waterOn(DateTime d) => get('water', dayKey(d))?.i('ml') ?? 0;

  void addWater(int ml) {
    final today = DateTime.now();
    put('water', dayKey(today), {'ml': max(0, waterOn(today) + ml)});
  }

  /// One source is used for a day; sources are never added together. When the
  /// chosen one has nothing for that day, the highest other one is shown.
  int stepsOn(DateTime d) {
    final r = get('steps', dayKey(d));
    if (r == null) return 0;
    final chosen = r.v[setting<String>('stepSource')];
    if (chosen is num) return chosen.toInt();
    return [for (final s in stepSources.keys) r.i(s)].reduce(max);
  }

  /// Takes in counts from the phone or Health Connect.
  void mergeSteps(String source, Map<String, int> counts) {
    final fresh = {
      for (final e in counts.entries)
        if (e.value > (find('steps', e.key)?.i(source) ?? -1)) e.key: e.value
    };
    if (fresh.isEmpty) return;
    run(() => fresh.forEach((day, n) => patch('steps', day, {source: n})));
  }

  List<Rec> get exercises => all('exercise').toList()
    ..sort((a, b) => a.created.compareTo(b.created));

  Rec? workoutOn(DateTime d, String exercise) =>
      get('workout', '${dayKey(d)}|$exercise');

  double amountOn(DateTime d, String exercise) =>
      workoutOn(d, exercise)?.d('amount') ?? 0;

  void addWorkout(String exercise, double amount) {
    final today = DateTime.now();
    patch('workout', '${dayKey(today)}|$exercise', {
      'day': dayKey(today),
      'exercise': exercise,
      'amount': max(0.0, amountOn(today, exercise) + amount),
    });
  }

  int exercisesDone(DateTime d) =>
      exercises.where((e) => amountOn(d, e.id) >= e.d('goal')).length;

  List<Rec> get sleeps => all('sleep').toList()
    ..sort((a, b) => b.at('start').compareTo(a.at('start')));

  static double hours(Rec sleep) =>
      sleep.at('end').difference(sleep.at('start')).inMinutes / 60;

  /// Why this sleep cannot be saved, or null when it is fine.
  String? sleepProblem(DateTime start, DateTime end, {String? except}) {
    if (!end.isAfter(start)) return 'Waking up must be after falling asleep.';
    if (end.difference(start).inMinutes > 24 * 60) {
      return 'That is more than 24 hours.';
    }
    for (final s in all('sleep')) {
      if (s.id != except &&
          start.isBefore(s.at('end')) &&
          end.isAfter(s.at('start'))) {
        return 'This overlaps another sleep record.';
      }
    }
    return null;
  }

  List<Rec> get weights =>
      all('weight').toList()..sort((a, b) => b.id.compareTo(a.id));

  /// Looks at the last 7 days, today included.
  Recovery recovery(DateTime now) {
    final r = Recovery();
    final today = dateOnly(now);
    var effort = 0;
    var rated = 0;
    for (var i = 0; i < 7; i++) {
      final key = dayKey(addDays(today, -i));
      final done = all('workout')
          .where((w) => w.s('day') == key && w.d('amount') > 0)
          .toList();
      if (done.isEmpty) {
        r.restDays++;
      } else {
        r.activeDays++;
        if (r.restDays == 0) r.inARow++;
      }
      for (final w in done) {
        r.minutes += w.d('minutes');
        if (w.i('effort') > 0) {
          effort += w.i('effort');
          rated++;
        }
      }
    }
    if (rated > 0) r.effort = effort / rated;
    final nights = sleeps
        .where((s) => s.at('end').isAfter(addDays(today, -6)))
        .map(hours)
        .toList();
    if (nights.isNotEmpty) {
      r.sleep = nights.reduce((a, b) => a + b) / nights.length;
    }
    return r;
  }
}

class Recovery {
  int activeDays = 0;
  int restDays = 0;
  int inARow = 0; // training days up to today without a rest
  double minutes = 0;
  double effort = 0; // 1 to 5, 0 = not rated
  double sleep = 0; // average hours, 0 = not logged

  String get advice {
    if (inARow >= 6) {
      return tr('You trained {0} days in a row. Take a rest day.', [inARow]);
    }
    if (effort >= 4 && activeDays >= 4) {
      return 'Your week was hard. Choose something light today.';
    }
    if (sleep > 0 && sleep < 6) {
      return 'You slept less than 6 hours on average. Go easy and sleep early.';
    }
    if (activeDays == 0) return 'No workouts this week. Start with a short walk.';
    return 'Your balance of training and rest looks good.';
  }
}
