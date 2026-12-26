import 'package:flutter/material.dart';

import 'calculator_page.dart';
import 'checks.dart';
import 'health.dart';
import 'history_page.dart';
import 'money.dart';
import 'money_page.dart';
import 'namaz.dart';
import 'prayer_times.dart';
import 'store.dart';
import 'system_health.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

/// Shows and hides amounts on Home and Money.
class HideButton extends StatelessWidget {
  HideButton({super.key});

  @override
  Widget build(BuildContext context) {
    final hidden = store.setting<bool>('hideAmounts');
    return IconButton(
        color: Colors.white,
        tooltip: tr(hidden ? 'Show amounts' : 'Hide amounts'),
        onPressed: () => store.set('hideAmounts', !hidden),
        icon: Icon(hidden
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined));
  }
}

class HomePage extends StatelessWidget {
  HomePage({super.key, required this.openTab});
  final void Function(int) openTab;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = dateOnly(now);
    final theme = Theme.of(context);
    final (waqt, at) = store.nextWaqt(now);
    final times = store.timesOn(today);
    final water = store.waterOn(today);
    final waterGoal = store.setting<int>('waterGoal');
    final steps = store.stepsOn(today);
    final stepGoal = store.setting<int>('stepGoal');
    final exercises = store.exercises.length;
    final done = store.exercisesDone(today);
    final month = store.monthTotals(now);
    final trouble = systemChecks.value.where((c) => c.status.bad).toList();
    final stepCheck = stepProblem;

    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Avatar(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt(tr('Hello, {0}', [store.userName]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            Txt(tr('{0}, offline', [fmtDate(now)]),
                style: theme.textTheme.bodySmall),
          ]),
        ),
        IconButton(
            tooltip: tr('Search'),
            onPressed: () => openPage(context, const SearchPage()),
            icon: const Icon(Icons.search)),
        IconButton(
            tooltip: tr('Calculator'),
            onPressed: () => openPage(context, const CalculatorPage()),
            icon: const Icon(Icons.calculate_outlined)),
      ]),
      const SizedBox(height: 16),
      if (trouble.isNotEmpty)
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: Icon(Icons.warning_amber, color: warnColor(context)),
            title: Txt(trouble.length == 1
                ? '${tr(trouble.first.name)}: ${tr(trouble.first.text)}'
                : tr('{0} things need attention', [trouble.length])),
            subtitle: const Txt('Open System Health'),
            onTap: () => openPage(context, const SystemHealthPage()),
          ),
        ),
      HeroCard(
        label: 'Total equity',
        value: shownMoney(store.totalEquity),
        note: tr('This month: {0} in, {1} out',
            [shownMoney(month.income), shownMoney(month.expense)]),
        action: HideButton(),
        children: [
          Row(children: [
            Expanded(
                child: HeroButton('Add money', Icons.add,
                    () => showTxSheet(context, 'income'))),
            const SizedBox(width: 8),
            Expanded(
                child: HeroButton('Expense', Icons.remove,
                    () => showTxSheet(context, 'expense'))),
          ]),
        ],
      ),
      for (final a in buildAlerts(store, now).take(4))
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: Icon(Icons.notifications_active_outlined,
                color: warnColor(context)),
            title: Txt(a.text),
            trailing: IconButton(
                tooltip: tr('Dismiss'),
                onPressed: () => dismissAlert(store, a.id),
                icon: const Icon(Icons.close)),
          ),
        ),
      Panel(
        title: tr('Namaz: {0} of 5', [store.prayedOn(today)]),
        action:
            TextButton(onPressed: () => openTab(3), child: const Txt('Details')),
        children: [
          Txt(tr('{0} at {1}, in {2}', [
            tr(waqtNames[waqt]!),
            fmtTime(at),
            fmtLeft(at.difference(now))
          ])),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final w in waqts)
              FilterChip(
                label: Txt(waqtNames[w]!),
                selected: countsAsPrayed.contains(store.prayerMark(today, w)),
                onSelected: (v) =>
                    store.markPrayer(today, w, v ? 'prayed' : null),
              ),
          ]),
          if (store.isFasting(today)) ...[
            const SizedBox(height: 8),
            Txt(tr('Fasting today. Sehri ends {0}, iftar {1}.',
                [fmtTime(times['fajr']), fmtTime(times['maghrib'])])),
          ],
        ],
      ),
      Panel(
        title: 'Health today',
        action:
            TextButton(onPressed: () => openTab(2), child: const Txt('Details')),
        children: [
          if (stepCheck == null)
            ProgressRow(
                label: 'Steps',
                text: tr('{0} of {1}', [steps, stepGoal]),
                value: steps / stepGoal)
          else
            Txt(tr('Steps: {0}', [tr(stepCheck.text)]),
                style: TextStyle(color: warnColor(context))),
          ProgressRow(
              label: 'Water',
              text: tr('{0} of {1} ml', [water, waterGoal]),
              value: water / waterGoal),
          ProgressRow(
              label: 'Workouts',
              text: tr('{0} of {1} done', [done, exercises]),
              value: exercises == 0 ? 0 : done / exercises),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: () =>
                  act(context, 'Added 250 ml', () => store.addWater(250)),
              icon: const Icon(Icons.water_drop_outlined),
              label: const Txt('Drank a glass (250 ml)')),
        ],
      ),
    ]);
  }
}
