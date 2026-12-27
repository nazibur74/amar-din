import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:amardin/bangla.dart';
import 'package:amardin/checks.dart';
import 'package:amardin/health.dart';
import 'package:amardin/lang.dart';
import 'package:amardin/money.dart';
import 'package:amardin/namaz.dart';
import 'package:amardin/prayer_times.dart';
import 'package:amardin/reminders.dart';
import 'package:amardin/store.dart';
import 'package:amardin/util.dart';

/// Stands in for the encrypted database.
class FakeVault {
  final rows = <String, String>{};
  int saves = 0;

  Future<void> save(String json) async {
    saves++;
    for (final item in jsonDecode(json) as List) {
      final name = (item as List)[0] as String;
      final row = item[1] as String?;
      if (row == null) {
        rows.remove(name);
      } else {
        rows[name] = row;
      }
    }
  }
}

Store newStore([FakeVault? vault]) {
  final s = Store(saver: (vault ?? FakeVault()).save)..firstSetup('Test');
  // Put the sun in step with this computer's clock, wherever the test runs.
  s.set('lng', DateTime(2027, 1, 10, 12).timeZoneOffset.inMinutes / 4);
  return s;
}

void main() {
  final day = DateTime(2027, 1, 5, 12);

  group('Bangla', () {
    tearDown(() => lang = 'en');

    test('text, numbers and dates change', () {
      expect(tr('{0} of {1}', [2, 5]), '2 of 5');
      lang = 'bn';
      expect(tr('Home'), 'হোম');
      expect(tr('{0} of {1}', [2, 5]), '৫ এর মধ্যে ২');
      expect(tr('My own account'), 'My own account');
      expect(fmtMoney(123456750), '৳১২,৩৪,৫৬৭.৫০');
      expect(parseNum(fmtNum(12.5)), 12.5);
      expect(plainNum(12.5), '12.5');
      expect(fmtDate(DateTime(2027, 1, 5)), 'মঙ্গল, ৫ জানু ২০২৭');
      expect(dayKey(DateTime(2027, 1, 5)), '2027-01-05');
    });

    test('every translation keeps its blanks', () {
      Set<String?> blanks(String s) =>
          RegExp(r'\{\d\}').allMatches(s).map((m) => m[0]).toSet();
      bangla.forEach((en, bn) => expect(blanks(bn), blanks(en), reason: en));
    });
  });

  group('money', () {
    test('calculator', () {
      expect(calculate('2+3×4'), 14);
      expect(calculate('(2+3)×4'), 20);
      expect(calculate('200+10%'), closeTo(220, 1e-9));
      expect(calculate('5÷0'), isNull);
      expect(calculate('5+'), isNull);
    });

    test('format', () {
      expect(fmtMoney(123456750), '৳12,34,567.50');
      expect(fmtMoney(-100000), '-৳1,000');
      expect(parseNum('১,২০০'), 1200);
      expect(parseNum('abc'), isNull);
    });

    test('balances follow income, expense, and a transfer with a fee', () {
      final s = newStore();
      s.saveTx(null, type: 'income', account: 'bkash', amount: 100000, date: day);
      s.saveTx(null,
          type: 'expense', account: 'bkash', amount: 20000, date: day, category: 'Food');
      s.saveTx(null,
          type: 'transfer', account: 'bkash', to: 'cash', amount: 30000, fee: 500, date: day);
      expect(s.balance('bkash'), 49500);
      expect(s.balance('cash'), 30000);
      expect(s.totalEquity, 79500);
      expect(s.monthTotals(day).expense, 20500);
      expect(s.monthTotals(day).net, 79500);
    });

    test('edit, delete, restore and undo keep the balance right', () {
      final s = newStore();
      s.saveTx('t', type: 'expense', account: 'cash', amount: 100, date: day);
      s.saveTx('t', type: 'expense', account: 'cash', amount: 300, date: day);
      expect(s.balance('cash'), -300);
      s.remove(s.get('tx', 't')!);
      expect(s.balance('cash'), 0);
      s.restore(s.bin.single);
      expect(s.balance('cash'), -300);
      final change = s.run(() =>
          s.saveTx('t', type: 'expense', account: 'cash', amount: 900, date: day));
      s.undo(change);
      expect(s.balance('cash'), -300);
    });

    test('every change is in the history with the old value', () {
      final s = newStore();
      s.saveTx('t', type: 'expense', account: 'cash', amount: 100, date: day);
      s.saveTx('t', type: 'expense', account: 'cash', amount: 300, date: day);
      final changed = s
          .all('audit')
          .where((a) => a.s('of') == 't' && a.s('action') == 'Changed')
          .single;
      expect((changed.v['before'] as Map)['amount'], 100);
      expect((changed.v['after'] as Map)['amount'], 300);
      expect(changed.s('by'), 'Test');
    });

    test('reconciling corrects the balance and keeps the reason', () {
      final s = newStore();
      s.reconcile('cash', 5000, 'Forgot a gift');
      expect(s.balance('cash'), 5000);
      expect(s.all('recon').single.s('reason'), 'Forgot a gift');
      expect(s.monthTotals(DateTime.now()).income, 0);
    });

    test('a repeated entry is noticed', () {
      final s = newStore();
      s.saveTx('t', type: 'expense', account: 'cash', amount: 100, date: day);
      Rec? twin(Duration later) =>
          s.similarTx('expense', 'cash', 100, day.add(later));
      expect(twin(const Duration(minutes: 5)), isNotNull);
      expect(twin(const Duration(hours: 2)), isNull);
    });
  });

  group('saving', () {
    test('one action is one save, and everything loads back', () async {
      final vault = FakeVault();
      final s = newStore(vault);
      await s.saved();
      final before = vault.saves;
      s.reconcile('cash', 5000, 'x'); // writes several records
      await s.saved();
      expect(vault.saves, before + 1);

      final copy = Store(saver: vault.save)..load(vault.rows.values.toList(), 0);
      expect(copy.balance('cash'), 5000);
      expect(copy.userName, 'Test');
      expect(copy.waterTimes, [420, 600, 720, 900, 1020, 1200, 1380]);
    });

    test('a failed save is reported', () async {
      final s = Store(saver: (_) async => throw Exception('full'));
      s.set('waterGoal', 3000);
      await s.saved();
      expect(s.saveFailed, isTrue);
    });

    test('the bin empties after 30 days', () {
      String row(String id, int daysAgo) => Rec('goal', id, {},
              created: day,
              updated: day,
              deleted: DateTime.now().subtract(Duration(days: daysAgo)))
          .encode();
      final s = Store(saver: FakeVault().save)
        ..load([row('old', 31), row('new', 2), 'broken'], 0);
      expect(s.bin.map((r) => r.id), ['new']);
      expect(s.unreadable, 1);
    });
  });

  group('namaz', () {
    test('times match the published times for Dhaka', () {
      void near(DateTime got, int h, int m) => expect(
          got.difference(DateTime(got.year, got.month, got.day, h, m)).inMinutes.abs(),
          lessThanOrEqualTo(2));
      final t = prayerTimesFor(DateTime(2026, 12, 26),
          lat: 23.8103, lng: 90.4125, utcOffsetHours: 6);
      near(t['fajr'], 5, 18);
      near(t['dhuhr'], 11, 59);
      near(t['asr'], 15, 43);
      near(t['maghrib'], 17, 19);
      near(t['isha'], 18, 40);
    });

    test('insights and streak', () {
      final s = newStore()..set('startDate', '2027-01-08');
      final now = DateTime(2027, 1, 10, 13);
      for (final w in waqts) {
        s.markPrayer(DateTime(2027, 1, 9), w, 'prayed');
      }
      s.markPrayer(now, 'fajr', 'qaza');
      s.markPrayer(now, 'tahajjud', 'prayed');
      final r = s.prayerStats(DateTime(2027, 1, 1), DateTime(2027, 1, 31), now);
      expect(r.due, 12); // 5 + 5 + Fajr and Dhuhr so far today
      expect(r.prayed, 6);
      expect(r.qaza, 1);
      expect(r.extras['tahajjud'], 1);
      expect(s.prayerStreak(now), 1);
    });

    test('own timetable replaces the calculated times', () {
      final s = newStore();
      s.set('manual', {'fajr': 330});
      expect(s.timesOn(day)['fajr'], isNot(DateTime(2027, 1, 5, 5, 30)));
      s.set('useManual', true);
      expect(s.timesOn(day)['fajr'], DateTime(2027, 1, 5, 5, 30));
    });
  });

  group('reminders', () {
    test('water comes at the chosen times and pauses for a fast', () {
      final s = newStore();
      final now = DateTime(2027, 1, 10);
      List<int> hours() => buildReminders(s, now, days: 1)
          .where((r) => r.id == 1)
          .map((r) => r.at.hour)
          .toList();
      expect(hours(), [7, 10, 12, 15, 17, 20, 23]);
      s.markFast(now, 'nafl', 'done');
      expect(hours().where((h) => h >= 7 && h <= 16), isEmpty);
      expect(hours(), containsAll([20, 23]));
    });

    test('a bill is announced two days early until it is paid', () {
      final s = newStore();
      s.put('bill', 'net', {'name': 'Internet', 'amount': 50000, 'day': 12});
      List<Reminder> bills() => buildReminders(s, DateTime(2027, 1, 9), days: 5)
          .where((r) => r.id == 7)
          .toList();
      expect(bills().single.at, DateTime(2027, 1, 10, 9));
      s.patch('bill', 'net', {'paid': ['2027-01']});
      expect(bills(), isEmpty);
    });
  });

  group('health', () {
    test('step sources are never added together', () {
      final s = newStore();
      s.mergeSteps('phone', {'2027-01-05': 5000});
      s.mergeSteps('hc', {'2027-01-05': 5200});
      s.mergeSteps('phone', {'2027-01-05': 100}); // a late, lower reading
      expect(s.stepsOn(day), 5000);
      s.set('stepSource', 'hc');
      expect(s.stepsOn(day), 5200);
    });

    test('sleep cannot overlap or run backwards', () {
      final s = newStore();
      final start = DateTime(2027, 1, 4, 23);
      final end = DateTime(2027, 1, 5, 6);
      expect(s.sleepProblem(start, end), isNull);
      expect(s.sleepProblem(end, start), isNotNull);
      s.put('sleep', 'a', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });
      expect(s.sleepProblem(DateTime(2027, 1, 5, 5), DateTime(2027, 1, 5, 8)),
          isNotNull);
      expect(s.sleepProblem(start, end, except: 'a'), isNull);
    });
  });

  group('checks', () {
    test('a clean store has no problems, and damage can be repaired', () {
      final s = newStore();
      final now = DateTime(2027, 1, 10);
      expect(checkRecords(s, now), isEmpty);
      s.saveTx(null, type: 'expense', account: 'gone', amount: 100, date: day);
      s.saveTx(null, type: 'expense', account: 'cash', amount: 200, date: day);
      s.saveTx(null, type: 'expense', account: 'cash', amount: 200, date: day);
      final found = checkRecords(s, now);
      expect(found.map((p) => p.title),
          unorderedEquals(['Transaction without an account', 'Same transaction twice']));
      for (final p in found) {
        p.fix!();
      }
      expect(checkRecords(s, now), isEmpty);
      expect(s.balance('cash'), -200);
    });

    test('alerts show and can be dismissed', () {
      final s = newStore();
      final now = DateTime(2027, 1, 5, 13);
      s.saveTx(null,
          type: 'expense', account: 'cash', amount: 600000, date: day, category: 'Rent');
      final ids = buildAlerts(s, now).map((a) => a.id).toList();
      expect(ids, contains('negative-cash-2027-01'));
      expect(ids.any((i) => i.startsWith('large-')), isTrue);
      dismissAlert(s, 'negative-cash-2027-01');
      expect(buildAlerts(s, now).map((a) => a.id),
          isNot(contains('negative-cash-2027-01')));
    });

    test('search and export find a transaction', () {
      final s = newStore();
      s.saveTx(null,
          type: 'expense', account: 'cash', amount: 15050, date: day,
          category: 'Food', note: 'Lunch');
      expect(search(s, 'lunch'), hasLength(1));
      expect(search(s, 'lunch', kind: 'prayer'), isEmpty);
      final sheet = exportTables(s).firstWhere((t) => t['name'] == 'Transactions');
      expect((sheet['rows'] as List)[1], containsAll(['Cash', '150.5', 'Lunch']));
    });
  });
}
