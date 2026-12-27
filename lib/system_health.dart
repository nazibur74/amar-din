/// System Health Center: real checks of the app's own parts.
library;

import 'package:flutter/material.dart';

import 'backup_page.dart';
import 'checks.dart';
import 'native.dart';
import 'profile_page.dart';
import 'session.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

enum Status {
  healthy('Healthy', Icons.check_circle_outline),
  unsupported('Not supported', Icons.block),
  notSet('Not configured', Icons.settings_outlined),
  permission('Permission required', Icons.lock_outline),
  warning('Warning', Icons.warning_amber),
  error('Error', Icons.error_outline);

  const Status(this.label, this.icon);
  final String label;
  final IconData icon;

  bool get bad => index >= permission.index;

  Color color(BuildContext c) => switch (this) {
        healthy => goodColor(c),
        warning || permission => warnColor(c),
        error => Theme.of(c).colorScheme.error,
        _ => Theme.of(c).colorScheme.onSurfaceVariant,
      };
}

class Check {
  Check(this.name, this.status, this.text, [this.action, this.onAction]);
  final String name;
  final Status status;
  final String text;
  final String? action;
  final void Function(BuildContext)? onAction;
}

final systemChecks = ValueNotifier<List<Check>>([]);
DateTime? lastCheck;

void _phoneSettings(BuildContext c) =>
    Native.visit<bool>('openSettings', {'page': 'app'});
void _batterySettings(BuildContext c) =>
    Native.visit<bool>('openSettings', {'page': 'battery'});

Future<void> runChecks() async {
  final h = asMap(await Native.tryCall<Object>('health'));
  if (h.isEmpty || session.stage != Stage.open) return;
  final now = DateTime.now();
  final out = <Check>[];

  final problems = checkRecords(store, now);
  void repair(BuildContext c) => openPage(c, const RepairPage());
  if (h['dbOk'] != true) {
    out.add(Check('Database', Status.error, 'The file is damaged. Restore a backup.',
        'Backups', (c) => openPage(c, const BackupPage())));
  } else if (store.saveFailed) {
    out.add(Check('Database', Status.error, 'The last change was not saved.'));
  } else if (problems.isNotEmpty) {
    out.add(Check('Database', Status.warning,
        tr('{0} records need attention.', [problems.length]), 'Review', repair));
  } else {
    out.add(Check('Database', Status.healthy,
        tr('File and balances checked. Size {0}.',
            [fmtBytes((h['dbBytes'] as num).toInt())])));
  }

  void backups(BuildContext c) => openPage(c, const BackupPage());
  final backupAt = (h['backupAt'] as num).toInt();
  final hours = backupAt == 0
      ? null
      : now
          .difference(DateTime.fromMillisecondsSinceEpoch(backupAt))
          .inHours;
  if (h['backupError'] != null) {
    out.add(Check('Backup', Status.error, 'The last backup failed.', 'Fix', backups));
  } else if (hours == null || hours > 48) {
    out.add(Check(
        'Backup',
        Status.warning,
        hours == null ? 'No backup yet.' : tr('The last backup is {0} days old.', [hours ~/ 24]),
        'Back up',
        backups));
  } else if (h['backupFolder'] != true) {
    out.add(Check('Backup', Status.notSet,
        'Saved only inside this phone. Choose a safe folder.', 'Choose', backups));
  } else {
    out.add(Check('Backup', Status.healthy,
        hours == 0
            ? 'Last backup less than an hour ago.'
            : tr('Last backup {0} hours ago.', [hours])));
  }

  final reminders = asMap(h['reminders']);
  void diagnostics(BuildContext c) => openPage(c, const DiagnosticsPage());
  if (h['notifications'] != true) {
    out.add(Check('Notifications', Status.permission,
        'Reminders cannot be shown.', 'Allow', _phoneSettings));
  } else if (h['exact'] != true) {
    out.add(Check('Notifications', Status.permission,
        'Reminders may be late. Allow alarms and reminders.', 'Allow', _phoneSettings));
  } else if (reminders['count'] == 0) {
    out.add(Check('Notifications', Status.notSet,
        'No reminders are scheduled.', 'Details', diagnostics));
  } else {
    out.add(Check('Notifications', Status.healthy,
        tr('{0} reminders scheduled.', [reminders['count'] as num]), 'Details', diagnostics));
  }

  final source = store.setting<String>('stepSource');
  final readAt = (h['stepsAt'] as num).toInt();
  if (source == 'manual') {
    out.add(Check('Steps', Status.healthy, 'Entered by hand.'));
  } else if (source == 'hc') {
    out.add(switch (h['healthConnect']) {
      'ok' => Check('Steps', Status.healthy, 'Reading from Health Connect.'),
      'denied' => Check('Steps', Status.permission,
          'Health Connect is not allowed yet.', 'Allow',
          (_) => Native.visit<bool>('requestHealthConnect')),
      _ => Check('Steps', Status.unsupported,
          'Health Connect needs Android 14 or newer.'),
    });
  } else if (h['steps'] == 'nosensor') {
    out.add(Check('Steps', Status.unsupported, 'This phone has no step sensor.'));
  } else if (h['steps'] == 'denied') {
    out.add(Check('Steps', Status.permission,
        'Allow physical activity to count steps.', 'Allow', _phoneSettings));
  } else if (readAt == 0) {
    out.add(Check('Steps', Status.warning, 'No reading yet. Walk a few steps.'));
  } else if (now.millisecondsSinceEpoch - readAt > 24 * 3600 * 1000) {
    out.add(Check('Steps', Status.warning,
        'No reading for a day. Steps may be missing.', 'Battery', _batterySettings));
  } else {
    final at = DateTime.fromMillisecondsSinceEpoch(readAt);
    out.add(Check('Steps', Status.healthy, tr('Last reading {0}.', [fmtTime(at)])));
  }
  if (h['battery'] != true) {
    out.add(Check('Battery', Status.warning,
        'The phone may stop steps and reminders. Set Amar Din to unrestricted.',
        'Open', _batterySettings));
  } else {
    out.add(Check('Battery', Status.healthy, 'Background work is allowed.'));
  }

  final free = (h['freeBytes'] as num).toInt();
  out.add(free < 200 << 20
      ? Check('Storage', Status.warning, tr('Only {0} free on this phone.', [fmtBytes(free)]))
      : Check('Storage', Status.healthy, tr('{0} free.', [fmtBytes(free)])));

  void security(BuildContext c) => openPage(c, const SecurityPage());
  out.add(store.setting<bool>('codeSaved')
      ? Check('Security', Status.healthy, 'Encrypted, with password and auto-lock.')
      : Check('Security', Status.warning, 'Your recovery code is not saved.',
          'Make a new one', security));
  out.add(Check('Sync', Status.notSet, 'Amar Din works offline on this phone only.'));

  lastCheck = now;
  systemChecks.value = out;
}

/// The step check when it needs attention, for the health screens.
Check? get stepProblem {
  for (final c in systemChecks.value) {
    if (c.name == 'Steps' && c.status != Status.healthy) return c;
  }
  return null;
}

class SystemHealthPage extends StatefulWidget {
  const SystemHealthPage({super.key});

  @override
  State<SystemHealthPage> createState() => _SystemHealthPageState();
}

class _SystemHealthPageState extends State<SystemHealthPage> {
  @override
  void initState() {
    super.initState();
    runChecks();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Txt('System Health'), actions: [
          IconButton(
              tooltip: tr('Check again'),
              onPressed: runChecks,
              icon: const Icon(Icons.refresh)),
        ]),
        body: ValueListenableBuilder<List<Check>>(
          valueListenable: systemChecks,
          builder: (context, checks, _) {
            if (checks.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            final worst = checks.fold(Status.healthy,
                (a, c) => c.status.bad && c.status.index > a.index ? c.status : a);
            return ListView(padding: const EdgeInsets.all(16), children: [
              Panel(children: [
                Row(children: [
                  Icon(worst.icon, color: worst.color(context), size: 40),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt(
                              worst == Status.healthy
                                  ? 'Everything is working'
                                  : 'Something needs attention',
                              style: Theme.of(context).textTheme.titleLarge),
                          Txt(lastCheck == null
                              ? ''
                              : tr('Checked at {0}', [fmtTime(lastCheck!)])),
                        ]),
                  ),
                ]),
              ]),
              for (final c in checks)
                Panel(children: [
                  Row(children: [
                    Icon(c.status.icon, color: c.status.color(context)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Txt(c.name,
                                style: Theme.of(context).textTheme.titleMedium),
                            Txt(c.status.label,
                                style: TextStyle(color: c.status.color(context))),
                            Txt(c.text),
                          ]),
                    ),
                    if (c.action != null)
                      TextButton(
                          onPressed: () => c.onAction!(context),
                          child: Txt(c.action!)),
                  ]),
                ]),
            ]);
          },
        ),
      );
}

/// Shows what is wrong with records and repairs only what the user approves.
class RepairPage extends StatelessWidget {
  const RepairPage({super.key});

  Future<void> _fix(BuildContext context, Problem p) async {
    try {
      await store.saved();
      await Native.call<bool>('backup'); // so the repair can be reversed
    } on NativeError {
      if (!context.mounted) return;
      if (!await confirm(context, 'Repair without a backup?',
          'The backup before this repair failed.', 'Repair')) {
        return;
      }
    }
    if (context.mounted) act(context, 'Repaired', p.fix!);
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Check records',
        build2: (context) {
          final problems = checkRecords(store, DateTime.now());
          return [
            if (problems.isEmpty)
              const Panel(title: 'No problems found', children: [
                Txt('Transactions, balances, prayers, water, steps and sleep '
                    'were checked.')
              ]),
            for (final p in problems)
              Panel(title: p.title, children: [
                Txt(p.detail),
                if (p.fix != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                        onPressed: () => _fix(context, p),
                        child: Txt(p.fixLabel!)),
                  ),
              ]),
          ];
        },
      );
}

/// Proves that reminders are really scheduled on this phone.
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  Map<String, dynamic> _h = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final h = asMap(await Native.tryCall<Object>('health'));
    if (mounted) setState(() => _h = h);
  }

  @override
  Widget build(BuildContext context) {
    final reminders = asMap(_h['reminders']);
    final next = reminders['next'] is List ? reminders['next'] as List : [];
    String yes(Object? v) => tr(v == true ? 'Yes' : 'No');
    return Scaffold(
      appBar: AppBar(title: const Txt('Reminder check')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(title: 'This phone', children: [
          Txt(tr('Notifications allowed: {0}', [yes(_h['notifications'])])),
          Txt(tr('Exact times allowed: {0}', [yes(_h['exact'])])),
          Txt(tr('Background work unrestricted: {0}', [yes(_h['battery'])])),
          Txt(tr('Reminders scheduled: {0}', [reminders['count'] as num? ?? 0])),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: () async {
                await Native.tryCall<bool>('testReminder');
                if (context.mounted) {
                  toast(context, 'A test reminder comes in 10 seconds.');
                }
              },
              child: const Txt('Send test reminder')),
          const SizedBox(height: 8),
          OutlinedButton(
              onPressed: () => _phoneSettings(context),
              child: const Txt('Open phone settings')),
        ]),
        Panel(title: 'Coming next', children: [
          if (next.isEmpty) const Txt('Nothing is scheduled.'),
          for (final m in next.map(asMap))
            Builder(builder: (_) {
              final at =
                  DateTime.fromMillisecondsSinceEpoch((m['t'] as num).toInt());
              return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Txt('${m['title']}'),
                  subtitle: Txt('${fmtDate(at)}, ${fmtTime(at)}'));
            }),
        ]),
      ]),
    );
  }
}
