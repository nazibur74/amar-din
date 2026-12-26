import 'package:flutter/material.dart';

import 'forms.dart';
import 'health.dart';
import 'native.dart';
import 'session.dart';
import 'store.dart';
import 'system_health.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

class HealthPage extends StatefulWidget {
  HealthPage({super.key});

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage> {
  int _tip = DateTime.now().day;

  Future<void> _goal(String key, String title) async {
    final v = await askNumber(context, title,
        initial: store.setting<int>(key), min: 1);
    if (v != null) store.set(key, v.round());
  }

  Future<void> _source() async {
    final v = await showForm(context, 'Where steps come from', [
      Field('source', 'Source', FieldType.choice,
          options: stepSources, initial: store.setting<String>('stepSource')),
    ]);
    if (v == null) return;
    store.set('stepSource', v['source'] as Object);
    if (v['source'] == 'hc') {
      final ok = await Native.visit<bool>('requestHealthConnect');
      if (ok != true && mounted) {
        toast(context, 'Health Connect needs Android 14 or newer.');
      }
      await session.readHealthConnect();
    }
    runChecks();
  }

  Future<void> _typeSteps() async {
    final v = await showForm(context, 'Enter steps', [
      const Field('steps', 'Steps', FieldType.number, max: 200000),
      Field('day', 'Day', FieldType.date, last: DateTime.now()),
    ]);
    if (v == null || !mounted) return;
    final n = (v['steps'] as double).round();
    if (n > 60000 &&
        !await confirm(context, 'Is this right?',
            tr('{0} steps in one day is very high.', [n]), 'Save')) {
      return;
    }
    if (!mounted) return;
    act(context, 'Steps saved', () {
      store.patch('steps', dayKey(v['day'] as DateTime), {'manual': n});
      store.set('stepSource', 'manual');
    });
    runChecks();
  }

  Future<void> _customWater() async {
    final v = await askNumber(context, 'Water (ml)', min: 1);
    if (v == null || !mounted) return;
    if (v > 2000 &&
        !await confirm(context, 'Is this right?',
            tr('{0} ml at once is a lot.', [fmtNum(v)]), 'Save')) {
      return;
    }
    if (mounted) _water(v.round());
  }

  void _water(int ml) => act(context, ml > 0 ? tr('Added {0} ml', [ml]) : tr('Removed {0} ml', [-ml]),
      () => store.addWater(ml));

  Future<void> _editExercise(Rec? e) async {
    final v = await showForm(context, e == null ? 'New exercise' : 'Edit exercise', [
      Field('name', 'Name', FieldType.text,
          initial: e == null ? null : tr(e.s('name')),
          hint: 'For example: Cycling'),
      Field('unit', 'Counted in', FieldType.choice,
          options: const {'reps': 'reps', 'km': 'km', 'min': 'min', 'sec': 'sec'},
          initial: e?.s('unit')),
      Field('goal', 'Daily goal', FieldType.number,
          initial: e?.d('goal') ?? 20, min: 0.1),
      Field('step', 'One tap adds', FieldType.number,
          initial: e?.d('step') ?? 5, min: 0.1),
    ]);
    if (v != null && mounted) {
      // An unchanged name stays translatable.
      if (e != null && v['name'] == tr(e.s('name'))) v['name'] = e.s('name');
      act(context, 'Exercise saved',
          () => store.put('exercise', e?.id ?? newId(), v));
    }
  }

  Future<void> _details(Rec e) async {
    final today = DateTime.now();
    final w = store.workoutOn(today, e.id);
    final v = await showForm(context, tr('{0} today', [tr(e.s('name'))]), [
      Field('amount', tr('Amount ({0})', [tr(e.s('unit'))]), FieldType.number,
          initial: w?.d('amount') ?? e.d('goal')),
      Field('minutes', 'Minutes', FieldType.number,
          initial: w?.d('minutes'), optional: true, max: 1440),
      Field('effort', 'How hard was it?', FieldType.choice,
          options: {
            '1': '1 easy',
            for (final i in const ['2', '3', '4']) i: digits(i),
            '5': '5 very hard',
          },
          initial: '${w == null || w.i('effort') == 0 ? 3 : w.i('effort')}'),
    ]);
    if (v == null || !mounted) return;
    act(
        context,
        'Workout saved',
        () => store.patch('workout', '${dayKey(today)}|${e.id}', {
              'day': dayKey(today),
              'exercise': e.id,
              'amount': v['amount'],
              'minutes': v['minutes'],
              'effort': int.parse(v['effort'] as String),
            }));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = dateOnly(DateTime.now());
    final steps = store.stepsOn(today);
    final stepGoal = store.setting<int>('stepGoal');
    final water = store.waterOn(today);
    final waterGoal = store.setting<int>('waterGoal');
    final problem = stepProblem;
    final r = store.recovery(DateTime.now());

    return ListView(padding: const EdgeInsets.all(16), children: [
      Panel(
        title: 'Steps today',
        action: PopupMenuButton<String>(
          onSelected: (v) => switch (v) {
            'goal' => _goal('stepGoal', 'Daily step goal'),
            'source' => _source(),
            _ => _typeSteps(),
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'goal', child: Txt('Change goal')),
            PopupMenuItem(value: 'source', child: Txt('Choose source')),
            PopupMenuItem(value: 'type', child: Txt('Enter by hand')),
          ],
        ),
        children: [
          if (problem != null) ...[
            Txt(problem.text, style: TextStyle(color: warnColor(context))),
            if (problem.action != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                    onPressed: () => problem.onAction!(context),
                    child: Txt(problem.action!)),
              ),
          ],
          // Do not show a number that may be wrong as if it were complete.
          Txt(problem != null && steps == 0 ? 'No count' : digits(steps),
              style: theme.textTheme.displaySmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          ProgressRow(
              label: tr('About {0} km', [fmtNum((steps * 0.07).round() / 100)]),
              text: tr('{0}% of {1}', [(100 * steps / stepGoal).round(), stepGoal]),
              value: steps / stepGoal),
          Txt(
              tr('Source: {0}', [
                tr(stepSources[store.setting<String>('stepSource')] ?? '')
              ]),
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          WeekBars(
              valueOn: store.stepsOn, unit: 'steps', goal: stepGoal.toDouble()),
        ],
      ),
      Panel(
        title: 'Water today',
        action: TextButton(
            onPressed: () => _goal('waterGoal', 'Daily water goal (ml)'),
            child: const Txt('Goal')),
        children: [
          ProgressRow(
              label: tr('{0} ml', [water]),
              text: water >= waterGoal
                  ? 'Goal reached'
                  : tr('{0} ml left', [waterGoal - water]),
              value: water / waterGoal),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(
                onPressed: () => _water(250), child: const Txt('+250 ml')),
            FilledButton.tonal(
                onPressed: () => _water(500), child: const Txt('+500 ml')),
            TextButton(onPressed: _customWater, child: const Txt('Other')),
            if (water > 0)
              TextButton(
                  onPressed: () => _water(-250), child: const Txt('-250 ml')),
          ]),
          const SizedBox(height: 8),
          WeekBars(
              valueOn: store.waterOn, unit: 'ml', goal: waterGoal.toDouble()),
        ],
      ),
      Panel(
        title: 'Workouts today',
        action: TextButton.icon(
            onPressed: () => _editExercise(null),
            icon: const Icon(Icons.add),
            label: const Txt('Add')),
        children: [
          for (final e in store.exercises) _exercise(today, e),
          Txt('Use the menu to add minutes and how hard it was.',
              style: theme.textTheme.bodySmall),
        ],
      ),
      Panel(title: 'Recovery, last 7 days', children: [
        Txt(tr('{0} workout days, {1} rest days', [r.activeDays, r.restDays])),
        if (r.minutes > 0) Txt(tr('{0} minutes of training', [fmtNum(r.minutes)])),
        if (r.effort > 0) Txt(tr('Average effort {0} of 5', [digits(r.effort.toStringAsFixed(1))])),
        Txt(r.sleep == 0
            ? 'No sleep logged'
            : tr('Average sleep {0} hours', [digits(r.sleep.toStringAsFixed(1))])),
        const SizedBox(height: 8),
        Txt(r.advice, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Txt('General guidance, not medical advice.',
            style: theme.textTheme.bodySmall),
      ]),
      Panel(children: [
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bedtime_outlined),
            title: const Txt('Sleep'),
            subtitle: Txt(store.sleeps.isEmpty
                ? 'Nothing logged'
                : tr('Last: {0} hours', [fmtNum(Health.hours(store.sleeps.first))])),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(context, const SleepPage())),
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.monitor_weight_outlined),
            title: const Txt('Weight'),
            subtitle: Txt(store.weights.isEmpty
                ? 'Nothing logged'
                : tr('Last: {0} kg', [fmtNum(store.weights.first.d('kg'))])),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(context, const WeightPage())),
      ]),
      Panel(
        title: 'Health tip',
        action: TextButton(
            onPressed: () => setState(() => _tip++),
            child: const Txt('Next tip')),
        children: [Txt(healthTips[_tip % healthTips.length])],
      ),
    ]);
  }

  Widget _exercise(DateTime today, Rec e) {
    final n = store.amountOn(today, e.id);
    final step = e.d('step');
    final unit = e.s('unit');
    return Row(children: [
      Expanded(
        child: ProgressRow(
            label: n >= e.d('goal') ? '${tr(e.s('name'))} ✓' : e.s('name'),
            text: tr('{0} of {1} {2}', [fmtNum(n), fmtNum(e.d('goal')), tr(unit)]),
            value: n / e.d('goal')),
      ),
      const SizedBox(width: 8),
      IconButton.filledTonal(
          tooltip: tr('Add {0} {1}', [fmtNum(step), tr(unit)]),
          onPressed: () => act(context, tr('Added {0} {1}', [fmtNum(step), tr(unit)]),
              () => store.addWorkout(e.id, step)),
          icon: const Icon(Icons.add)),
      PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'details') _details(e);
          if (v == 'edit') _editExercise(e);
          if (v == 'delete') {
            act(context, 'Moved to bin', () => store.remove(e));
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'details', child: Txt('Enter details')),
          PopupMenuItem(value: 'edit', child: Txt('Edit exercise')),
          PopupMenuItem(value: 'delete', child: Txt('Move to bin')),
        ],
      ),
    ]);
  }
}

class SleepPage extends StatelessWidget {
  const SleepPage({super.key});

  Future<void> _edit(BuildContext context, Rec? r) async {
    final now = DateTime.now();
    final v = await showForm(
      context,
      r == null ? 'Log sleep' : 'Edit sleep',
      [
        Field('start', 'Fell asleep', FieldType.moment,
            initial: r?.at('start') ??
                DateTime(now.year, now.month, now.day - 1, 23),
            last: now),
        Field('end', 'Woke up', FieldType.moment,
            initial: r?.at('end') ?? DateTime(now.year, now.month, now.day, 6),
            last: now),
      ],
      check: (v) => store.sleepProblem(
          v['start'] as DateTime, v['end'] as DateTime,
          except: r?.id),
    );
    if (v == null || !context.mounted) return;
    act(
        context,
        'Sleep saved',
        () => store.put('sleep', r?.id ?? newId(), {
              'start': (v['start'] as DateTime).toIso8601String(),
              'end': (v['end'] as DateTime).toIso8601String(),
            }));
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Sleep',
        add: () => _edit(context, null),
        build2: (context) => [
          Panel(title: 'Last 7 nights', children: [
            WeekBars(
                valueOn: (d) => store.sleeps
                    .where((s) => dateOnly(s.at('end')) == d)
                    .fold<double>(0, (sum, s) => sum + Health.hours(s)),
                unit: 'hours',
                goal: 8),
          ]),
          if (store.sleeps.isEmpty)
            const Txt('Tap + to log when you slept and woke up.'),
          for (final s in store.sleeps.take(60))
            ListTile(
              title: Txt(tr('{0} hours', [fmtNum(Health.hours(s))])),
              subtitle: Txt(tr('{0}, {1} to {2}', [
                fmtDate(s.at('end')),
                fmtTime(s.at('start')),
                fmtTime(s.at('end'))
              ])),
              onTap: () => _edit(context, s),
              trailing: IconButton(
                  tooltip: tr('Move to bin'),
                  onPressed: () =>
                      act(context, 'Moved to bin', () => store.remove(s)),
                  icon: const Icon(Icons.delete_outline)),
            ),
        ],
      );
}

class WeightPage extends StatelessWidget {
  const WeightPage({super.key});

  Future<void> _edit(BuildContext context, Rec? r) async {
    final v = await showForm(context, 'Weight', [
      Field('kg', 'Weight (kg)', FieldType.number,
          initial: r?.d('kg'), min: 20, max: 300),
      if (r == null) Field('day', 'Day', FieldType.date, last: DateTime.now()),
    ]);
    if (v == null || !context.mounted) return;
    act(
        context,
        'Weight saved',
        () => store.put('weight', r?.id ?? dayKey(v['day'] as DateTime),
            {'kg': v['kg']}));
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Weight',
        add: () => _edit(context, null),
        build2: (context) {
          final all = store.weights;
          return [
            if (all.isEmpty) const Txt('Tap + to log your weight.'),
            if (all.length > 1)
              Panel(title: 'Change', children: [
                Txt(tr('{0} kg since {1}', [
                  fmtNum(all.first.d('kg') - all.last.d('kg')),
                  fmtDate(DateTime.parse(all.last.id))
                ])),
              ]),
            for (final w in all.take(100))
              ListTile(
                title: Txt(tr('{0} kg', [fmtNum(w.d('kg'))])),
                subtitle: Txt(fmtDate(DateTime.parse(w.id))),
                onTap: () => _edit(context, w),
                trailing: IconButton(
                    tooltip: tr('Move to bin'),
                    onPressed: () =>
                        act(context, 'Moved to bin', () => store.remove(w)),
                    icon: const Icon(Icons.delete_outline)),
              ),
          ];
        },
      );
}
