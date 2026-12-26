/// Alerts, the record checker, search and export tables.
library;

import 'health.dart';
import 'money.dart';
import 'namaz.dart';
import 'prayer_times.dart';
import 'store.dart';
import 'util.dart';
import 'lang.dart';

// ---------- alerts ----------

class Alert {
  Alert(this.id, this.text);
  final String id; // includes the period, so a dismissed one can return later
  final String text;
}

List<Alert> buildAlerts(Store s, DateTime now) {
  final out = <Alert>[];
  bool on(String k) => s.setting<bool>('a_$k');
  final month = Money.monthKey(now);
  final totals = s.monthTotals(now);

  if (on('spend')) {
    var past = 0;
    var months = 0;
    for (var i = 1; i <= 3; i++) {
      final e = s.monthTotals(DateTime(now.year, now.month - i)).expense;
      if (e > 0) {
        past += e;
        months++;
      }
    }
    final percent = s.setting<int>('spendPercent');
    if (months > 0 && totals.expense > past / months * (1 + percent / 100)) {
      out.add(Alert('spend-$month',
          tr('You have spent {0} this month. Your usual month is {1}.',
              [fmtMoney(totals.expense), fmtMoney(past ~/ months)])));
    }
  }
  final budget = s.setting<int>('budget');
  if (budget > 0 && totals.expense > budget) {
    out.add(Alert('budget-$month',
        tr('You are {0} over your monthly budget.',
            [fmtMoney(totals.expense - budget)])));
  }
  s.intMap('limits').forEach((category, limit) {
    if ((totals.byCategory[category] ?? 0) > limit) {
      out.add(Alert('limit-$category-$month', tr('{0} is over its limit.', [tr(category)])));
    }
  });
  if (on('large')) {
    for (final t in s.all('tx')) {
      if (t.s('type') == 'expense' &&
          t.i('amount') >= s.setting<int>('largeExpense') &&
          now.difference(t.at('date')).inDays < 3) {
        out.add(Alert('large-${t.id}',
            tr('Large expense: {0} for {1}.',
                [fmtMoney(t.i('amount')), tr(t.s('category'))])));
      }
    }
  }
  if (on('negative')) {
    for (final a in s.accounts) {
      if (s.balance(a.id) < 0) {
        out.add(Alert('negative-${a.id}-$month',
            tr('{0} is below zero: {1}.',
                [tr(a.s('name')), fmtMoney(s.balance(a.id))])));
      }
    }
  }
  if (on('savings') && totals.net < 0) {
    out.add(Alert('savings-$month',
        tr('Your total is {0} lower than at the start of the month.',
            [fmtMoney(-totals.net)])));
  }
  if (on('recon')) {
    final days = s.setting<int>('reconDays');
    final overdue = s.accounts.where((a) {
      final last = s.lastReconciled(a.id) ?? a.created;
      return s.balance(a.id) != 0 && now.difference(last).inDays >= days;
    }).map((a) => tr(a.s('name')));
    if (overdue.isNotEmpty) {
      out.add(Alert('recon-$month',
          tr('Compare these with their real balance: {0}.',
              [overdue.join(', ')])));
    }
  }
  for (final b in s.all('bill')) {
    final due = s.billDate(b, now);
    final days = due.difference(dateOnly(now)).inDays;
    if (!s.billPaid(b, now) && days <= 3) {
      out.add(Alert('bill-${b.id}-$month',
          tr(days < 0 ? '{0} bill was due on {1}.' : '{0} bill is due on {1}.',
              [b.s('name'), fmtDate(due)])));
    }
  }
  final hidden = s.get('settings', 'app')?.v['dismissed'];
  return hidden is List
      ? out.where((a) => !hidden.contains(a.id)).toList()
      : out;
}

void dismissAlert(Store s, String id) {
  final old = s.get('settings', 'app')?.v['dismissed'];
  final list = [if (old is List) ...old, id];
  s.set('dismissed',
      list.length > 200 ? list.sublist(list.length - 200) : list);
}

// ---------- record checker ----------

class Problem {
  Problem(this.title, this.detail, this.fixLabel, this.fix);
  final String title;
  final String detail;
  final String? fixLabel;
  final void Function()? fix;
}

List<Problem> checkRecords(Store s, DateTime now) {
  final out = <Problem>[];
  if (s.unreadable > 0) {
    out.add(Problem(tr('{0} unreadable records', [s.unreadable]),
        'Restore a backup from before the damage.', null, null));
  }

  final txs = s.transactions;
  const types = {'income', 'expense', 'transfer', 'fix'};
  for (final t in txs) {
    final what =
        tr('{0} on {1}', [fmtMoney(t.i('amount')), fmtDate(t.at('date'))]);
    final amountOk = t.s('type') == 'fix' ? t.i('amount') != 0 : t.i('amount') > 0;
    if (!types.contains(t.s('type')) ||
        !amountOk ||
        DateTime.tryParse(t.s('date')) == null) {
      out.add(Problem('Incomplete transaction', what, 'Move to bin',
          () => s.remove(t)));
      continue;
    }
    for (final id in [t.s('account'), if (t.s('type') == 'transfer') t.s('to')]) {
      if (s.get('account', id) == null) {
        final old = s.find('account', id);
        out.add(Problem('Transaction without an account', what,
            'Bring the account back', () {
          if (old != null) {
            s.restore(old);
          } else {
            s.put('account', id.isEmpty ? newId() : id,
                {'name': 'Recovered', 'opening': 0, 'order': 99});
          }
        }));
      }
    }
  }
  // Near repeats were already confirmed when typing, so only entries that
  // match in every field and the same minute count here.
  final seen = <String>{};
  for (final t in txs.reversed) {
    final minute = t.s('date').length < 16 ? '' : t.s('date').substring(0, 16);
    if (!seen.add([
      for (final k in ['type', 'account', 'to', 'category', 'note']) t.s(k),
      t.i('amount'),
      minute
    ].join('|'))) {
      out.add(Problem(
          'Same transaction twice',
          '${tr(t.s('category'))}, '
              '${tr('{0} on {1}', [fmtMoney(t.i('amount')), fmtDate(t.at('date'))])}',
          'Move one to bin',
          () => s.remove(t)));
    }
  }

  // Add everything up a second way and compare.
  var expected = 0;
  for (final a in s.all('account')) {
    expected += a.i('opening');
  }
  final ever = s.totals(DateTime(1900), DateTime(3000));
  if (expected + ever.net != s.totalEquity) {
    out.add(Problem(
        'Balances do not add up',
        tr(
            'Accounts show {0}, transactions give {1}. Fix the entries above first.',
            [fmtMoney(s.totalEquity), fmtMoney(expected + ever.net)]),
        null,
        null));
  }

  for (final p in s.all('prayer')) {
    final day = DateTime.tryParse(p.id);
    final bad = p.v.entries
        .where((e) =>
            !(waqtNames.containsKey(e.key) || extraPrayers.containsKey(e.key)) ||
            !prayerMarks.containsKey(e.value))
        .map((e) => e.key)
        .toList();
    if (day == null || day.isAfter(now)) {
      out.add(Problem('Prayer record with a wrong date', p.id, 'Move to bin',
          () => s.remove(p)));
    } else if (bad.isNotEmpty) {
      out.add(Problem('Unknown prayer mark', p.id, 'Clear those marks', () {
        s.put('prayer', p.id, {...p.v}..removeWhere((k, _) => bad.contains(k)));
      }));
    }
  }
  for (final w in s.all('water')) {
    if (w.i('ml') < 0) {
      out.add(Problem('Negative water', w.id, 'Set to 0',
          () => s.put('water', w.id, {'ml': 0})));
    }
  }
  for (final r in s.all('steps')) {
    for (final k in stepSources.keys) {
      if (r.i(k) > 100000) {
        out.add(Problem('Unlikely step count', tr('{0} steps on {1}', [r.i(k), digits(r.id)]),
            'Remove that count', () {
          s.put('steps', r.id, {...r.v}..remove(k));
        }));
      }
    }
  }
  for (final r in s.all('sleep')) {
    final why = s.sleepProblem(r.at('start'), r.at('end'), except: r.id);
    if (why != null) {
      out.add(Problem(tr('Sleep on {0}', [fmtDate(r.at('end'))]), why, 'Move to bin',
          () => s.remove(r)));
    }
  }
  return out;
}

// ---------- names, search and export ----------

const kindNames = {
  'account': 'Account',
  'tx': 'Transaction',
  'goal': 'Goal',
  'loan': 'Loan',
  'bill': 'Bill',
  'recon': 'Balance check',
  'prayer': 'Prayer',
  'fast': 'Fast',
  'ramadan': 'Ramadan dates',
  'exercise': 'Exercise',
  'workout': 'Workout',
  'sleep': 'Sleep',
  'weight': 'Weight',
  'water': 'Water',
  'steps': 'Steps',
  'profile': 'Profile',
};

/// One line that says what a record is.
String describe(Store s, String kind, String id, Map<String, dynamic> v) {
  final r = Rec(kind, id, v, created: DateTime.now(), updated: DateTime.now());
  switch (kind) {
    case 'tx':
      final where = r.s('type') == 'transfer'
          ? tr('{0} to {1}', [s.accountName(r.s('account')), s.accountName(r.s('to'))])
          : s.accountName(r.s('account'));
      final sign = r.s('type') == 'expense' ? '-' : '';
      return [
        tr(r.s('category')),
        '$sign${fmtMoney(r.i('amount'))}',
        where,
        if (r.s('note').isNotEmpty) r.s('note'),
      ].join(', ');
    case 'account':
      return tr('{0}, opening {1}',
              [tr(r.s('name')), fmtMoney(r.i('opening'))]) +
          (r.b('archived') ? tr(', archived') : '');
    case 'loan':
      return '${r.s('person')}, ${tr(r.s('way') == 'lent' ? 'I lent' : 'I owe')} '
          '${tr('{0}, paid {1}', [fmtMoney(r.i('amount')), fmtMoney(r.i('paid'))])}';
    case 'goal' || 'bill':
      return '${r.s('name')}, ${fmtMoney(r.i('amount'))}';
    case 'recon':
      return tr('{0}, recorded {1}, real {2}', [
        s.accountName(r.s('account')),
        fmtMoney(r.i('recorded')),
        fmtMoney(r.i('actual'))
      ]);
    case 'prayer':
      return v.isEmpty
          ? tr('{0}, nothing marked', [digits(id)])
          : [
              digits(id),
              for (final e in v.entries)
                '${tr(waqtNames[e.key] ?? extraPrayers[e.key] ?? e.key)} '
                    '${tr(prayerMarks[e.value] ?? '${e.value}').toLowerCase()}'
            ].join(', ');
    case 'fast':
      return '${digits(id)}, ${tr(fastTypes[r.s('type')] ?? '')} '
          '${tr(fastStates[r.s('state')] ?? '').toLowerCase()}';
    case 'ramadan':
      return tr('From {0}, {1} days', [digits(r.s('start')), r.i('days')]);
    case 'exercise':
      return tr('{0}, goal {1} {2}',
          [tr(r.s('name')), fmtNum(r.d('goal')), tr(r.s('unit'))]);
    case 'workout':
      final e = s.find('exercise', r.s('exercise'));
      return '${digits(r.s('day'))}, ${tr(e?.s('name') ?? 'Workout')}, '
          '${fmtNum(r.d('amount'))} ${tr(e?.s('unit') ?? '')}';
    case 'sleep':
      return '${fmtDate(r.at('end'))}, '
          '${tr('{0} hours', [fmtNum(Health.hours(r))])}';
    case 'weight':
      return '${digits(id)}, ${tr('{0} kg', [fmtNum(r.d('kg'))])}';
    case 'water':
      return '${digits(id)}, ${tr('{0} ml', [r.i('ml')])}';
    case 'steps':
      return [
        digits(id),
        for (final e in stepSources.entries)
          if (v[e.key] != null) '${tr(e.value)} ${digits(r.i(e.key))}'
      ].join(', ');
    case 'profile':
      return r.s('name');
  }
  return id;
}

/// The day a record belongs to.
DateTime dateOf(Rec r) => switch (r.kind) {
      'tx' => r.at('date'),
      'sleep' => r.at('end'),
      'workout' => r.at('day'),
      'prayer' ||
      'fast' ||
      'weight' ||
      'water' ||
      'steps' =>
        DateTime.tryParse(r.id) ?? r.created,
      _ => r.created,
    };

List<Rec> search(Store s, String text,
    {String? kind, DateTime? from, DateTime? to}) {
  final words = asciiDigits(text).toLowerCase().split(' ').where((w) => w.isNotEmpty);
  final out = s.everything.where((r) {
    if (r.deleted != null || !kindNames.containsKey(r.kind)) return false;
    if (kind != null && r.kind != kind) return false;
    final d = dateOf(r);
    if (from != null && d.isBefore(from)) return false;
    if (to != null && !d.isBefore(addDays(to, 1))) return false;
    final line = asciiDigits('${tr(kindNames[r.kind]!)} '
            '${describe(s, r.kind, r.id, r.v)} ${fmtDate(d)}')
        .toLowerCase()
        .replaceAll(',', '');
    return words.every((w) => line.contains(w.replaceAll(',', '')));
  }).toList();
  out.sort((a, b) => dateOf(b).compareTo(dateOf(a)));
  return out;
}

String _taka(int paisa) => plainNum(paisa / 100);

List<Map<String, Object>> exportTables(Store s) {
  Map<String, Object> table(
          String name, List<String> head, Iterable<List<String>> rows) =>
      {
        'name': tr(name),
        'rows': [
          [for (final h in head) tr(h)],
          ...rows
        ]
      };
  List<Rec> byDate(String kind) =>
      s.all(kind).toList()..sort((a, b) => dateOf(a).compareTo(dateOf(b)));
  String stamp(DateTime d) =>
      d.toIso8601String().substring(0, 16).replaceFirst('T', ' ');

  return [
    table('Accounts', ['Account', 'Balance (taka)', 'Archived'], [
      for (final a in s.all('account'))
        [
          tr(a.s('name')),
          _taka(s.balance(a.id)),
          tr(a.b('archived') ? 'Yes' : 'No')
        ]
    ]),
    table('Transactions', [
      'Date', 'Type', 'Account', 'To', 'Amount (taka)', 'Fee', 'Category', 'Note' //
    ], [
      for (final t in byDate('tx'))
        [
          stamp(t.at('date')),
          tr(t.s('type') == 'fix' ? 'correction' : t.s('type')),
          s.accountName(t.s('account')),
          t.s('to').isEmpty ? '' : s.accountName(t.s('to')),
          _taka(t.i('amount')),
          _taka(t.i('fee')),
          tr(t.s('category')),
          t.s('note'),
        ]
    ]),
    table('Loans', ['Person', 'Type', 'Amount', 'Paid'], [
      for (final l in s.all('loan'))
        [
          l.s('person'),
          tr(l.s('way') == 'lent' ? 'I lent' : 'I owe'),
          _taka(l.i('amount')),
          _taka(l.i('paid'))
        ]
    ]),
    table('Prayers', [
      'Date', ...waqtNames.values, ...extraPrayers.values //
    ], [
      for (final p in byDate('prayer'))
        [
          p.id,
          for (final k in [...waqts, ...extraPrayers.keys])
            tr(prayerMarks[p.v[k]] ?? '')
        ]
    ]),
    table('Fasting', ['Date', 'Type', 'Result'], [
      for (final f in byDate('fast'))
        [
          f.id,
          tr(fastTypes[f.s('type')] ?? ''),
          tr(fastStates[f.s('state')] ?? '')
        ]
    ]),
    table('Steps and water', ['Date', 'Steps', 'Water (ml)'], [
      for (final day in ({
        for (final r in s.all('steps')) r.id,
        for (final r in s.all('water')) r.id
      }.toList()
        ..sort()))
        [
          day,
          '${s.stepsOn(DateTime.parse(day))}',
          '${s.waterOn(DateTime.parse(day))}'
        ]
    ]),
    table('Workouts', ['Date', 'Exercise', 'Amount', 'Unit', 'Minutes', 'Effort'], [
      for (final w in byDate('workout'))
        [
          w.s('day'),
          tr(s.find('exercise', w.s('exercise'))?.s('name') ?? ''),
          plainNum(w.d('amount')),
          tr(s.find('exercise', w.s('exercise'))?.s('unit') ?? ''),
          plainNum(w.d('minutes')),
          '${w.i('effort')}',
        ]
    ]),
    table('Sleep', ['Asleep', 'Awake', 'Hours'], [
      for (final r in byDate('sleep'))
        [stamp(r.at('start')), stamp(r.at('end')), plainNum(Health.hours(r))]
    ]),
    table('Weight', ['Date', 'Kg'], [
      for (final r in byDate('weight')) [r.id, plainNum(r.d('kg'))]
    ]),
  ];
}
