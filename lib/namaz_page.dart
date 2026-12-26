import 'package:flutter/material.dart';

import 'forms.dart';
import 'money_page.dart';
import 'namaz.dart';
import 'native.dart';
import 'prayer_times.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

class NamazPage extends StatelessWidget {
  NamazPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          TabBar(tabs: [
            Tab(text: tr('Prayers')),
            Tab(text: tr('Insights')),
            Tab(text: tr('Fasting')),
          ]),
          Expanded(
            // Not const: these must rebuild when a record changes.
            child: TabBarView(children: [_Prayers(), _Insights(), _Fasting()]),
          ),
        ]),
      );
}

/// Where the times come from, for example "Dhaka, Karachi (18°, 18°)".
String timesSource() => store.setting<bool>('useManual')
    ? 'Your own timetable'
    : '${tr(store.setting<String>('city'))}, '
        '${tr(methods[store.setting<String>('method')]?.name ?? '')}, '
        '${tr(store.setting<bool>('hanafi') ? 'Hanafi Asr' : 'Standard Asr')}';

class _Prayers extends StatefulWidget {
  @override
  State<_Prayers> createState() => _PrayersState();
}

class _PrayersState extends State<_Prayers> {
  int _back = 0; // days before today

  @override
  Widget build(BuildContext context) {
    final day = addDays(dateOnly(DateTime.now()), -_back);
    final times = store.timesOn(day);
    final streak = store.prayerStreak(DateTime.now());

    return ListView(padding: const EdgeInsets.all(16), children: [
      PeriodBar(
        label: _back == 0
            ? 'Today'
            : _back == 1
                ? 'Yesterday'
                : fmtDate(day),
        back: () => setState(() => _back++),
        forward: _back == 0 ? null : () => setState(() => _back--),
      ),
      Panel(title: tr('{0} of 5 waqt', [store.prayedOn(day)]), children: [
        for (final w in waqts)
          _row(day, w, waqtNames[w]!, fmtTime(times[w]), full: true),
        const SizedBox(height: 8),
        Txt(
            streak == 0
                ? 'Pray all five to start a streak.'
                : tr(
                    streak == 1
                        ? 'All five prayed for 1 day.'
                        : 'All five prayed {0} days in a row.',
                    [streak]),
            style: Theme.of(context).textTheme.bodySmall),
      ]),
      Panel(title: 'Extra prayers', children: [
        for (final e in extraPrayers.entries)
          if (e.key != 'tarawih' ||
              store.isRamadan(day) ||
              store.isRamadan(addDays(day, 1)) ||
              store.prayerMark(day, 'tarawih') != null)
            _row(
                day,
                e.key,
                e.value,
                e.key == 'tahajjud'
                    ? tr('Last third: {0} to {1}', [
                        fmtTime(store.tahajjudStart(day)),
                        fmtTime(times['fajr'])
                      ])
                    : null),
      ]),
      Card(
        child: ListTile(
          leading: const Icon(Icons.schedule),
          title: const Txt('Prayer time settings'),
          subtitle: Txt(timesSource()),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, const PrayerSettingsPage()),
        ),
      ),
    ]);
  }

  Widget _row(DateTime day, String id, String name, String? sub,
      {bool full = false}) {
    final mark = store.prayerMark(day, id);
    return Row(children: [
      Expanded(
        child: CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: countsAsPrayed.contains(mark),
          onChanged: (v) => act(context, tr(v! ? '{0} marked' : '{0} cleared', [tr(name)]),
              () => store.markPrayer(day, id, v ? 'prayed' : null)),
          title: Txt(name),
          subtitle: sub == null ? null : Txt(sub),
        ),
      ),
      if (full)
        PopupMenuButton<String>(
          tooltip: tr('Choose a mark for {0}', [tr(name)]),
          onSelected: (v) => act(context, tr('{0} changed', [tr(name)]),
              () => store.markPrayer(day, id, v.isEmpty ? null : v)),
          itemBuilder: (_) => [
            for (final e in prayerMarks.entries)
              PopupMenuItem(value: e.key, child: Txt(e.value)),
            const PopupMenuItem(value: '', child: Txt('Clear')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Txt(prayerMarks[mark] ?? 'Mark'),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
    ]);
  }
}

class _Insights extends StatefulWidget {
  @override
  State<_Insights> createState() => _InsightsState();
}

class _InsightsState extends State<_Insights> {
  int _mode = 1; // 0 day, 1 week, 2 month, 3 year
  int _back = 0;

  (DateTime, DateTime, String) _period(DateTime today) {
    if (_mode == 0) {
      final d = addDays(today, -_back);
      return (d, d, fmtDate(d));
    }
    if (_mode == 1) {
      final a = addDays(weekStart(today), -7 * _back);
      final b = addDays(a, 6);
      return (
        a,
        b,
        tr('{0} to {1}', [
          '${digits(a.day)} ${tr(monthNames[a.month - 1])}',
          '${digits(b.day)} ${tr(monthNames[b.month - 1])} ${digits(b.year)}'
        ])
      );
    }
    if (_mode == 2) {
      final a = DateTime(today.year, today.month - _back);
      return (
        a,
        DateTime(a.year, a.month + 1, 0),
        '${tr(monthNames[a.month - 1])} ${digits(a.year)}'
      );
    }
    final y = today.year - _back;
    return (DateTime(y), DateTime(y, 12, 31), digits(y));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final (from, to, label) = _period(dateOnly(now));
    final s = store.prayerStats(from, to, now);

    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<int>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 0, label: Txt('Day')),
          ButtonSegment(value: 1, label: Txt('Week')),
          ButtonSegment(value: 2, label: Txt('Month')),
          ButtonSegment(value: 3, label: Txt('Year')),
        ],
        selected: {_mode},
        onSelectionChanged: (v) => setState(() {
          _mode = v.first;
          _back = 0;
        }),
      ),
      PeriodBar(
        label: label,
        back: () => setState(() => _back++),
        forward: _back == 0 ? null : () => setState(() => _back--),
      ),
      Panel(title: 'Waqt prayed', children: [
        Txt(tr('{0} of {1}', [s.prayed, s.due]),
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(fontWeight: FontWeight.bold)),
        ProgressRow(
            label: '${digits((s.percent * 100).round())}%',
            text: tr('{0} missed', [s.due - s.prayed]),
            value: s.percent),
        Txt(tr('{0} in jamaat, {1} qaza, {2} excused',
            [s.jamaat, s.qaza, s.excused])),
        if (_mode > 0) ...[const SizedBox(height: 8), _chart(from, to, now)],
      ]),
      Panel(title: 'By prayer', children: [
        for (final w in waqts)
          ProgressRow(
              label: waqtNames[w]!,
              text: digits(s.perWaqt[w]!),
              value: s.due == 0 ? 0 : s.perWaqt[w]! / (s.due / 5)),
      ]),
      Panel(title: 'Extra prayers', children: [
        if (s.extras.isEmpty) const Txt('None marked in this period.'),
        for (final e in s.extras.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Txt(extraPrayers[e.key]!)),
              Txt(digits(e.value)),
            ]),
          ),
      ]),
    ]);
  }

  /// One bar per day, or per month in the year view.
  Widget _chart(DateTime from, DateTime to, DateTime now) {
    if (_mode == 3) {
      final counts = [
        for (var m = 1; m <= 12; m++)
          store
              .prayerStats(
                  DateTime(from.year, m), DateTime(from.year, m + 1, 0), now)
              .prayed
      ];
      return Bars(
        values: [for (final c in counts) c.toDouble()],
        labels: [for (var m = 1; m <= 12; m++) digits(m)],
        tips: [
          for (var i = 0; i < 12; i++) tr('{0}: {1} waqt', [tr(monthNames[i]), counts[i]])
        ],
        max: 155,
      );
    }
    final days = <DateTime>[];
    for (var d = from; !d.isAfter(to); d = addDays(d, 1)) {
      days.add(d);
    }
    return Bars(
      values: [for (final d in days) store.prayedOn(d).toDouble()],
      labels: [
        for (final d in days)
          _mode == 1
              ? dayNames[d.weekday - 1]
              : (d.day == 1 || d.day % 5 == 0 ? digits(d.day) : '')
      ],
      tips: [for (final d in days) tr('{0}: {1} of 5', [fmtDate(d), store.prayedOn(d)])],
      max: 5,
    );
  }
}

class _Fasting extends StatelessWidget {
  Future<void> _mark(BuildContext context, DateTime day) async {
    final old = store.get('fast', dayKey(day));
    final v = await showForm(context, fmtDate(day), [
      Field('state', 'Result', FieldType.choice,
          options: {...fastStates, 'clear': 'Clear'}, initial: old?.s('state')),
      Field('type', 'Type', FieldType.choice,
          options: fastTypes,
          initial:
              old?.s('type') ?? (store.isRamadan(day) ? 'ramadan' : 'nafl')),
    ]);
    if (v == null || !context.mounted) return;
    act(context, 'Fast saved', () {
      if (v['state'] != 'clear') {
        store.markFast(day, v['type'] as String, v['state'] as String);
      } else if (old != null) {
        store.remove(old);
      }
    });
  }

  Future<void> _dates(BuildContext context, Rec? r) async {
    final v = await showForm(context, 'Ramadan dates', [
      Field('start', 'First day of fasting', FieldType.date,
          initial: r?.at('start')),
      Field('days', 'Length', FieldType.choice,
          options: const {'29': '29 days', '30': '30 days'},
          initial: '${r?.i('days') ?? 30}'),
    ]);
    if (v == null || !context.mounted) return;
    final start = v['start'] as DateTime;
    act(
        context,
        'Dates saved',
        () => store.put('ramadan', r?.id ?? '${start.year}-${start.month}', {
              'start': dayKey(start),
              'days': int.parse(v['days'] as String),
            }));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = dateOnly(now);
    final times = store.timesOn(today);
    final small = Theme.of(context).textTheme.bodySmall;
    final current = store.ramadanFor(today);
    final past = store.all('ramadan').where((r) => r.id != current?.id).toList()
      ..sort((a, b) => b.s('start').compareTo(a.s('start')));

    String button(DateTime d) =>
        fastStates[store.get('fast', dayKey(d))?.s('state')] ?? 'mark';

    return ListView(padding: const EdgeInsets.all(16), children: [
      Panel(title: 'Today', children: [
        Txt(tr('Sehri ends {0}. Iftar {1}.',
            [fmtTime(times['fajr']), fmtTime(times['maghrib'])])),
        if (store.isFasting(today) && now.isBefore(times['maghrib']))
          Txt(now.isBefore(times['fajr'])
              ? tr('{0} until sehri ends', [fmtLeft(times['fajr'].difference(now))])
              : tr('{0} until iftar', [fmtLeft(times['maghrib'].difference(now))])),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonal(
              onPressed: () => _mark(context, today),
              child: Txt(tr('Today: {0}', [tr(button(today))]))),
          OutlinedButton(
              onPressed: () => _mark(context, addDays(today, 1)),
              child: Txt(tr('Tomorrow: {0}', [tr(button(addDays(today, 1)))]))),
          TextButton(
              onPressed: () async {
                final d = await showDatePicker(
                    context: context,
                    initialDate: today,
                    firstDate: DateTime(2000),
                    lastDate: addDays(today, 365));
                if (d != null && context.mounted) await _mark(context, d);
              },
              child: const Txt('Another day')),
        ]),
        const SizedBox(height: 8),
        Txt(
            'On a fasting day, daytime water reminders stop and you get sehri '
            'and iftar alerts. Mark tomorrow as completed to turn them on. '
            'Check the times against your local mosque.',
            style: small),
      ]),
      if (current != null)
        _ramadan(context, current)
      else
        OutlinedButton(
            onPressed: () => _dates(context, null),
            child: const Txt('Set Ramadan dates')),
      Panel(
        title: 'Earlier and later years',
        action: TextButton(
            onPressed: () => _dates(context, null), child: const Txt('Add')),
        children: [
          if (past.isEmpty) const Txt('Each Ramadan is kept here.'),
          for (final r in past)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Txt(tr('Ramadan {0}', [r.at('start').year])),
              subtitle: Txt(tr('{0} of {1} completed', [_count(r, 'done'), r.i('days')])),
              onTap: () => _dates(context, r),
            ),
        ],
      ),
      Panel(title: tr('Completed in {0}', [today.year]), children: [
        for (final e in fastTypes.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Txt(e.value)),
              Txt(digits(store.fasts(
                  e.key, 'done', (d) => d.startsWith('${today.year}-')))),
            ]),
          ),
      ]),
    ]);
  }

  int _count(Rec r, String state) {
    final a = dayKey(r.at('start'));
    final b = dayKey(addDays(r.at('start'), r.i('days')));
    return store.fasts('ramadan', state,
        (d) => d.compareTo(a) >= 0 && d.compareTo(b) < 0);
  }

  Widget _ramadan(BuildContext context, Rec r) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      title: tr('Ramadan {0}', [r.at('start').year]),
      action: TextButton(
          onPressed: () => _dates(context, r), child: const Txt('Dates')),
      children: [
        Txt(tr(
            'From {0}. The moon decides the date, so correct it if needed.',
            [fmtDate(r.at('start'))])),
        Txt(tr('{0} completed, {1} missed, {2} excused', [
          _count(r, 'done'),
          _count(r, 'missed'),
          _count(r, 'excused')
        ])),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < r.i('days'); i++)
            Builder(builder: (_) {
              final day = addDays(r.at('start'), i);
              final state = store.get('fast', dayKey(day))?.s('state');
              return Semantics(
                button: true,
                label: tr('Day {0}, {1}',
                    [i + 1, tr(fastStates[state] ?? 'not marked')]),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _mark(context, day),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: switch (state) {
                      null => scheme.surfaceContainerHighest,
                      'done' => scheme.primaryContainer,
                      'missed' => scheme.errorContainer,
                      _ => scheme.tertiaryContainer,
                    },
                    child: Txt(
                        switch (state) {
                          'done' => '✓',
                          'missed' => '✕',
                          'excused' => 'E',
                          _ => digits(i + 1),
                        },
                        style: TextStyle(color: scheme.onSurface)),
                  ),
                ),
              );
            }),
        ]),
      ],
    );
  }
}

class PrayerSettingsPage extends StatelessWidget {
  const PrayerSettingsPage({super.key});

  Future<void> _here(BuildContext context) async {
    try {
      final at = await Native.visit<List<Object?>>('location');
      if (at == null) return;
      store.patch('settings', 'app', {
        'city': 'My location',
        'lat': (at[0] as num).toDouble(),
        'lng': (at[1] as num).toDouble(),
      });
      if (context.mounted) toast(context, 'Location updated.');
    } on NativeError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  void _adjust(String w, int by) {
    final all = store.intMap('adjust');
    store.set('adjust', {...all, w: (all[w] ?? 0) + by});
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Prayer times',
        build2: (context) {
          final manual = store.setting<bool>('useManual');
          final times = store.timesOn(DateTime.now());
          final city = store.setting<String>('city');
          return [
            Panel(title: 'In use now', children: [Txt(timesSource())]),
            Panel(title: 'Place', children: [
              Wrap(spacing: 8, children: [
                for (final c in cities.entries)
                  ChoiceChip(
                    label: Txt(c.key),
                    selected: city == c.key,
                    onSelected: (_) => store.patch('settings', 'app', {
                      'city': c.key,
                      'lat': c.value.$1,
                      'lng': c.value.$2,
                    }),
                  ),
                ChoiceChip(
                    label: const Txt('My location'),
                    selected: city == 'My location',
                    onSelected: (_) => _here(context)),
              ]),
            ]),
            Panel(title: 'Method', children: [
              Wrap(spacing: 8, children: [
                for (final m in methods.entries)
                  ChoiceChip(
                    label: Txt(m.value.name),
                    selected: store.setting<String>('method') == m.key,
                    onSelected: (_) => store.set('method', m.key),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Txt('Hanafi Asr'),
                subtitle: const Txt('Off uses the earlier Asr time'),
                value: store.setting<bool>('hanafi'),
                onChanged: (v) => store.set('hanafi', v),
              ),
            ]),
            Panel(title: 'Match your mosque', children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Txt('Use my own timetable'),
                subtitle: const Txt('Type fixed times and update them yourself'),
                value: manual,
                onChanged: (v) => store.set('useManual', v),
              ),
              for (final w in waqts)
                Row(children: [
                  Expanded(child: Txt('${tr(waqtNames[w]!)}  ${fmtTime(times[w])}')),
                  if (manual)
                    TextButton(
                        onPressed: () async {
                          final t = await askTime(context,
                              times[w].hour * 60 + times[w].minute);
                          if (t != null) {
                            store.set('manual', {...store.intMap('manual'), w: t});
                          }
                        },
                        child: const Txt('Set'))
                  else ...[
                    IconButton(
                        tooltip: tr('One minute earlier'),
                        onPressed: () => _adjust(w, -1),
                        icon: const Icon(Icons.remove)),
                    Txt(digits(store.intMap('adjust')[w] ?? 0)),
                    IconButton(
                        tooltip: tr('One minute later'),
                        onPressed: () => _adjust(w, 1),
                        icon: const Icon(Icons.add)),
                  ],
                ]),
              Txt('Sehri ends at Fajr and iftar is at Maghrib, so changes '
                  'here correct those too.',
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
          ];
        },
      );
}
