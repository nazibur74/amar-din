/// Backups: save, list, preview and restore.
library;

import 'package:flutter/material.dart';

import 'checks.dart';
import 'gate.dart';
import 'native.dart';
import 'session.dart';
import 'store.dart';
import 'system_health.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

class BackupItem {
  BackupItem(this.ref, this.time, this.bytes, this.outside);
  final String ref;
  final DateTime time;
  final int bytes;
  final bool outside;
  String get place => '${tr(outside ? 'Your backup folder' : 'Inside this phone')}'
      ', ${fmtBytes(bytes)}';
}

String fmtBytes(int b) => digits(b < 1 << 20
    ? '${(b / 1024).ceil()} KB'
    : '${(b / (1 << 20)).toStringAsFixed(1)} MB');

DateTime? _millis(Object? v) => v is int && v > 0
    ? DateTime.fromMillisecondsSinceEpoch(v)
    : null;

Future<List<BackupItem>> listBackups() async {
  final list = await Native.tryCall<List<Object?>>('backups') ?? [];
  return [
    for (final m in list.map(asMap))
      BackupItem(
          m['ref'] as String,
          _millis(m['time']) ?? DateTime(2000),
          (m['size'] as num).toInt(),
          m['outside'] as bool)
  ];
}

Future<void> restoreFromFile(BuildContext context) async {
  try {
    final ref = await Native.visit<String>('pickBackup');
    if (ref != null && context.mounted) await restoreBackup(context, ref);
  } on NativeError catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

/// Asks for the backup's password, shows what is inside, then restores it.
Future<void> restoreBackup(BuildContext context, String ref) async {
  final field = TextEditingController();
  final secret = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Txt('Open the backup'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Txt('Enter the password you used when this backup was made, '
            'or its recovery code.'),
        PasswordField('Password or recovery code', field, autofocus: true),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Txt('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, field.text),
            child: const Txt('Open')),
      ],
    ),
  );
  if (secret == null || secret.isEmpty || !context.mounted) return;
  try {
    toast(context, 'Opening the backup...');
    final data = asMap(await Native.call<Object>(
        'openBackup', {'ref': ref, 'secret': secret}));
    final counts = <String, int>{};
    for (final text in (data['rows'] as List).cast<String>()) {
      final r = Rec.decode(text);
      final name = r == null || r.deleted != null ? null : kindNames[r.kind];
      if (name != null) counts[name] = (counts[name] ?? 0) + 1;
    }
    final made = _millis(data['created']) ?? DateTime(2000);
    if (!context.mounted) return;
    final yes = await confirm(
        context,
        'Restore this backup?',
        [
          tr('Made on {0}.', ['${fmtDate(made)}, ${fmtTime(made)}']),
          counts.entries
              .map((e) => '${tr(e.key)}: ${digits(e.value)}')
              .join('\n'),
          tr('It replaces everything in the app now. The password becomes the '
              'one from this backup. What you have now is backed up first.'),
        ].join('\n\n'),
        'Restore');
    if (!yes) return;
    await store.saved();
    await Native.call<bool>('applyBackup');
    await session.restored();
  } on NativeError catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  List<BackupItem>? _items;
  Map<String, dynamic> _state = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await listBackups();
    final state = asMap(await Native.tryCall<Object>('health'));
    if (mounted) {
      setState(() {
        _items = items;
        _state = state;
      });
    }
    runChecks();
  }

  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      await store.saved();
      await Native.call<bool>('backup');
      if (mounted) toast(context, 'Backup saved and checked.');
    } on NativeError catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _folder() async {
    try {
      final done = await Native.visit<String>('pickFolder');
      if (done != null && mounted) await _backup();
    } on NativeError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _millis(_state['backupAt']);
    final error = _state['backupError'] as String?;
    final folder = _state['backupFolder'] == true;
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Txt('Backup')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(title: 'Daily backup', children: [
          Txt(last == null
              ? 'No backup yet.'
              : tr('Last good backup: {0}',
                  ['${fmtDate(last)}, ${fmtTime(last)}'])),
          if (error != null)
            Txt(tr('The last try failed: {0}', [tr(error)]),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: _busy ? null : _backup,
              icon: const Icon(Icons.backup_outlined),
              label: Txt(_busy ? 'Working...' : 'Back up now')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: _busy ? null : _folder,
              icon: const Icon(Icons.folder_outlined),
              label: Txt(folder ? 'Change folder' : 'Choose a folder')),
          const SizedBox(height: 8),
          Txt(folder
              ? 'Backups are also copied to your folder.'
              : 'Backups are only inside the app now, and are lost if you '
                  'uninstall it or lose the phone. Choose a folder on Google '
                  'Drive or a memory card. If Drive is not in the list, choose '
                  'a phone folder and copy it to a safe place often.'),
          const SizedBox(height: 8),
          Txt(
              'Backups are encrypted and open only with your password or '
              'recovery code. The newest 7 are kept, plus one a week for 4 '
              'more weeks.',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
        Panel(title: 'Restore', children: [
          OutlinedButton(
              onPressed: () => restoreFromFile(context),
              child: const Txt('Choose a backup file')),
          if (items == null)
            const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator())),
          for (final b in items ?? const <BackupItem>[])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Txt('${fmtDate(b.time)}, ${fmtTime(b.time)}'),
              subtitle: Txt(b.place),
              trailing: const Icon(Icons.restore),
              onTap: () => restoreBackup(context, b.ref),
            ),
        ]),
      ]),
    );
  }
}
