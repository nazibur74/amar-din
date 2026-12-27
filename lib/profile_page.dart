/// Profile, settings and About.
library;

import 'dart:convert';

import 'package:flutter/material.dart';

import 'backup_page.dart';
import 'checks.dart';
import 'developer.dart';
import 'forms.dart';
import 'gate.dart';
import 'history_page.dart';
import 'namaz_page.dart';
import 'native.dart';
import 'session.dart';
import 'store.dart';
import 'system_health.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

class ProfilePage extends StatelessWidget {
  ProfilePage({super.key});

  Future<void> _name(BuildContext context) async {
    final v = await showForm(context, 'Your name',
        [Field('name', 'Name', FieldType.text, initial: store.userName)]);
    if (v != null && context.mounted) {
      act(context, 'Name changed', () => store.patch('profile', 'me', v));
    }
  }

  Future<void> _photo(BuildContext context) async {
    try {
      final photo = await Native.visit<String>('pickPhoto');
      if (photo != null) store.patch('profile', 'me', {'photo': photo});
    } on NativeError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trouble = systemChecks.value.where((c) => c.status.bad).length;
    final hasPhoto = (store.get('profile', 'me')?.s('photo') ?? '').isNotEmpty;

    Widget link(IconData icon, String title, String sub, Widget page) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Txt(title),
        subtitle: Txt(sub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(context, page));

    return ListView(padding: const EdgeInsets.all(16), children: [
      Panel(children: [
        Row(children: [
          Avatar(radius: 36),
          const SizedBox(width: 16),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt(store.userName,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold)),
              Wrap(children: [
                TextButton(
                    onPressed: () => _name(context),
                    child: const Txt('Change name')),
                TextButton(
                    onPressed: () => _photo(context),
                    child: Txt(hasPhoto ? 'Change photo' : 'Add photo')),
                if (hasPhoto)
                  TextButton(
                      onPressed: () =>
                          store.patch('profile', 'me', {'photo': ''}),
                      child: const Txt('Remove photo')),
              ]),
            ]),
          ),
        ]),
      ]),
      const Panel(title: 'Language', children: [LanguageSwitch()]),
      Panel(title: 'Appearance', children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
                value: 'system',
                icon: Icon(Icons.brightness_auto_outlined),
                label: Txt('Phone')),
            ButtonSegment(
                value: 'light',
                icon: Icon(Icons.light_mode_outlined),
                label: Txt('Light')),
            ButtonSegment(
                value: 'dark',
                icon: Icon(Icons.dark_mode_outlined),
                label: Txt('Dark')),
          ],
          selected: {session.theme},
          onSelectionChanged: (v) => session.setTheme(v.first),
        ),
      ]),
      Panel(title: 'Settings', children: [
        link(Icons.lock_outline, 'Security', 'Password, PIN, fingerprint, auto-lock',
            const SecurityPage()),
        link(Icons.notifications_outlined, 'Reminders',
            'Water, workouts, prayers and bills', const RemindersPage()),
        link(Icons.schedule, 'Prayer times', timesSource(),
            const PrayerSettingsPage()),
        link(Icons.warning_amber, 'Money alerts', 'What to warn about',
            const AlertsPage()),
      ]),
      Panel(title: 'Your data', children: [
        link(Icons.monitor_heart_outlined, 'System Health',
            trouble == 0 ? 'Everything is working' : tr('{0} need attention', [trouble]),
            const SystemHealthPage()),
        link(Icons.backup_outlined, 'Backup', 'Save and restore', const BackupPage()),
        link(Icons.file_download_outlined, 'Export', 'Excel, PDF or CSV',
            const ExportPage()),
        link(Icons.rule, 'Check records', 'Find and repair problems',
            const RepairPage()),
        link(Icons.history, 'Change history', 'Who changed what, and when',
            const AuditPage()),
        link(Icons.delete_outline, 'Bin', 'Restore deleted records',
            const BinPage()),
      ]),
      Panel(children: [
        link(Icons.info_outline, 'About', '$appName $appVersion', const AboutPage()),
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout),
            title: const Txt('Lock now'),
            onTap: session.lock),
      ]),
      const Footer(),
    ]);
  }
}

class Footer extends StatelessWidget {
  const Footer({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(children: [
          const DeveloperLine(),
          Txt(copyright,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Txt('About')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const SizedBox(height: 16),
          const Center(child: Logo(size: 88)),
          const SizedBox(height: 12),
          Txt(appName,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          Txt(tr('Version {0}', [appVersion]), textAlign: TextAlign.center),
          const SizedBox(height: 24),

          const Panel(title: 'Privacy', children: [
            Txt('Your records are encrypted and stay on this phone. Amar Din '
                'does not use the internet and sends nothing to anyone. Step '
                'counts and upcoming reminders are kept outside the encrypted '
                'records, so they work while the app is locked.'),
          ]),
          OutlinedButton(
              onPressed: () => showLicensePage(
                  context: context,
                  applicationName: appName,
                  applicationVersion: appVersion,
                  applicationLegalese: copyright),
              child: const Txt('Open-source licences')),
          const Footer(),
        ]),
      );
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key});

  /// Asks for passwords in a dialog. Null when cancelled.
  Future<List<String>?> _ask(
      BuildContext context, String title, List<String> labels,
      {bool pin = false, String? Function(List<String>)? check}) {
    final fields = [for (final _ in labels) TextEditingController()];
    String? error;
    return showDialog<List<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Txt(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < labels.length; i++)
                PasswordField(labels[i], fields[i], pin: pin),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Txt(error!,
                      style: TextStyle(color: Theme.of(c).colorScheme.error)),
                ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Txt('Cancel')),
            FilledButton(
                onPressed: () {
                  final v = [
                    for (final f in fields) pin ? asciiDigits(f.text) : f.text
                  ];
                  final problem = check?.call(v);
                  if (problem == null) {
                    Navigator.pop(c, v);
                  } else {
                    setState(() => error = problem);
                  }
                },
                child: const Txt('Continue')),
          ],
        ),
      ),
    );
  }

  Future<void> _run(BuildContext context, String done,
      Future<void> Function() step) async {
    try {
      await step();
      if (context.mounted) toast(context, done);
    } on NativeError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
    await session.refresh();
  }

  Future<void> _password(BuildContext context) async {
    final v = await _ask(
        context,
        'Change password',
        ['Current password', 'New password', 'New password again'],
        check: (v) => passwordProblem(v[1], v[2]));
    if (v == null || !context.mounted) return;
    await _run(context, 'Password changed.',
        () => Native.call<bool>('changePassword', {'old': v[0], 'new': v[1]}));
  }

  Future<void> _code(BuildContext context) async {
    final v = await _ask(context, 'New recovery code', ['Your password']);
    if (v == null || !context.mounted) return;
    try {
      final code = await Native.call<String>('newRecovery', {'password': v[0]});
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Txt('Your new recovery code'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              RecoveryCode(code),
              const Txt('Keep it away from this phone. The old code no longer '
                  'works here, but still opens older backups.'),
            ]),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(c),
                child: const Txt('I have saved it')),
          ],
        ),
      );
      store.set('codeSaved', true);
      runChecks();
    } on NativeError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> _pin(BuildContext context, bool on) async {
    if (!on) {
      await _run(context, 'PIN turned off.',
          () => Native.call<bool>('setPin', {'pin': null}));
      return;
    }
    final v = await _ask(context, 'Choose a 6-digit PIN', ['PIN', 'PIN again'],
        pin: true,
        check: (v) => !RegExp(r'^\d{6}$').hasMatch(v[0])
            ? 'Use exactly 6 digits.'
            : v[0] != v[1]
                ? 'The two PINs are not the same.'
                : null);
    if (v == null || !context.mounted) return;
    await _run(context, 'PIN set.',
        () => Native.call<bool>('setPin', {'pin': v[0]}));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) => LivePage(
          title: 'Security',
          build2: (context) => [
            Panel(title: 'Login', children: [
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Change password'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _password(context)),
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Make a new recovery code'),
                  subtitle: Txt(store.setting<bool>('codeSaved')
                      ? 'You saved your code'
                      : 'Your code is not saved yet'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _code(context)),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Fingerprint or face'),
                  subtitle: Txt(session.bioAvailable
                      ? 'Anyone enrolled on this phone can then open the app'
                      : 'Not available on this phone'),
                  value: session.hasBio,
                  onChanged: !session.bioAvailable
                      ? null
                      : (v) => _run(
                          context,
                          v ? 'Fingerprint or face is on.' : 'Turned off.',
                          () => Native.call<bool>('setBio', {'on': v}))),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Quick PIN'),
                  subtitle: const Txt(
                      'Only after an auto-lock. A fresh start asks for the password.'),
                  value: session.hasPin,
                  onChanged: (v) => _pin(context, v)),
            ]),
            Panel(title: 'Lock after leaving the app', children: [
              Wrap(spacing: 8, children: [
                for (final (seconds, label) in const [
                  (0, 'At once'),
                  (60, '1 minute'),
                  (300, '5 minutes'),
                  (900, '15 minutes'),
                ])
                  ChoiceChip(
                      label: Txt(label),
                      selected: store.setting<int>('autoLock') == seconds,
                      onSelected: (_) => store.set('autoLock', seconds)),
              ]),
            ]),
            Panel(title: 'Privacy', children: [
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Hide in recent apps'),
                  subtitle: const Txt('Also blocks screenshots'),
                  value: session.secure,
                  onChanged: session.setSecure),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Hide amounts'),
                  value: store.setting<bool>('hideAmounts'),
                  onChanged: (v) => store.set('hideAmounts', v)),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Txt('Private notifications'),
                  subtitle: const Txt('Reminders do not say what they are for'),
                  value: store.setting<bool>('privateNotifications'),
                  onChanged: (v) => store.set('privateNotifications', v)),
            ]),
          ],
        ),
      );
}

class RemindersPage extends StatelessWidget {
  const RemindersPage({super.key});

  Widget _switch(String key, String title, {String? sub}) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Txt(title),
        subtitle: sub == null ? null : Txt(sub),
        value: store.setting<bool>('r_$key'),
        onChanged: (v) => store.set('r_$key', v),
      );

  Widget _time(BuildContext context, String title, String key) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Txt(title),
        trailing: Txt(fmtMinutes(store.setting<int>(key))),
        onTap: () async {
          final t = await askTime(context, store.setting<int>(key));
          if (t != null) store.set(key, t);
        },
      );

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Reminders',
        build2: (context) => [
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: const Txt('Check that reminders work'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(context, const DiagnosticsPage()),
            ),
          ),
          Panel(title: 'Water', children: [
            _switch('water', 'Drink water',
                sub: 'Quiet from Fajr to Maghrib when you fast'),
            Wrap(spacing: 8, children: [
              for (final m in store.waterTimes)
                InputChip(
                    label: Txt(fmtMinutes(m)),
                    onDeleted: () => store.set('waterTimes',
                        store.waterTimes.where((x) => x != m).toList())),
              ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Txt('Time'),
                  onPressed: () async {
                    final t = await askTime(context, 14 * 60);
                    if (t != null && !store.waterTimes.contains(t)) {
                      store.set('waterTimes', [...store.waterTimes, t]);
                    }
                  }),
            ]),
          ]),
          Panel(title: 'Exercise', children: [
            _switch('workout', 'Workout'),
            _time(context, 'Workout time', 'workoutTime'),
            _switch('walk', 'Daily walk'),
            _time(context, 'Walk time', 'walkTime'),
          ]),
          Panel(title: 'Namaz and fasting', children: [
            _switch('prayer', 'Five daily prayers'),
            _switch('tahajjud', 'Tahajjud',
                sub: 'When the last third of the night starts'),
            _switch('fast', 'Sehri and iftar', sub: 'On fasting days'),
          ]),
          Panel(title: 'Money', children: [
            _switch('bill', 'Bills', sub: '9 AM, 2 days before the due date'),
          ]),
          const Txt('Reminders are planned 30 days ahead each time you open '
              'the app.'),
        ],
      );
}

class AlertsPage extends StatelessWidget {
  const AlertsPage({super.key});

  Widget _switch(String key, String title, String sub) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Txt(title),
        subtitle: Txt(sub),
        value: store.setting<bool>('a_$key'),
        onChanged: (v) => store.set('a_$key', v),
      );

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Money alerts',
        build2: (context) {
          final percent = store.setting<int>('spendPercent');
          final large = store.setting<int>('largeExpense');
          final days = store.setting<int>('reconDays');
          return [
            Panel(
              title: 'Limits',
              action: TextButton(
                  onPressed: () async {
                    final v = await showForm(context, 'Alert limits', [
                      Field('percent', 'Above a usual month (%)',
                          FieldType.number, initial: percent, min: 1, max: 1000),
                      Field('large', 'Large expense', FieldType.money,
                          initial: large, min: 1),
                      Field('days', 'Days between balance checks',
                          FieldType.number, initial: days, min: 1, max: 365),
                    ]);
                    if (v == null) return;
                    store.patch('settings', 'app', {
                      'spendPercent': (v['percent'] as double).round(),
                      'largeExpense': v['large'],
                      'reconDays': (v['days'] as double).round(),
                    });
                  },
                  child: const Txt('Edit')),
              children: [
                _switch('spend', 'High spending',
                    tr('{0}% above your last 3 months', [percent])),
                _switch('large', 'Large expense', tr('{0} or more', [fmtMoney(large)])),
                _switch('negative', 'Negative balance', 'Any account below 0'),
                _switch('savings', 'Savings went down', 'Lower than on the 1st'),
                _switch('recon', 'Balance check due', tr('After {0} days', [days])),
              ],
            ),
            const Txt('Budget limits and bills due soon always show on Home.'),
          ];
        },
      );
}

class ExportPage extends StatelessWidget {
  const ExportPage({super.key});

  Future<void> _export(BuildContext context, String format, String end) async {
    if (!await confirm(
        context,
        'Export without encryption?',
        'Anyone who gets this file can read your money, health and prayer '
            'records. Keep it somewhere private.',
        'Export')) {
      return;
    }
    try {
      final done = await Native.visit<String>('export', {
        'format': format,
        'name': 'amardin-${dayKey(DateTime.now())}.$end',
        'tables': jsonEncode(exportTables(store)),
      });
      if (done != null && context.mounted) toast(context, 'Exported.');
    } on NativeError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Txt('Export')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Panel(title: 'Reports to read elsewhere', children: [
            const Txt('Accounts, transactions, loans, prayers, fasting, steps, '
                'water, workouts, sleep and weight.'),
            const SizedBox(height: 12),
            for (final (format, end, label) in const [
              ('xlsx', 'xlsx', 'Excel file'),
              ('pdf', 'pdf', 'PDF file'),
              ('csv', 'zip', 'CSV files in a zip'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                    onPressed: () => _export(context, format, end),
                    child: Txt(label)),
              ),
            const Txt('An export cannot be restored. Use Backup for that.'),
          ]),
        ]),
      );
}
