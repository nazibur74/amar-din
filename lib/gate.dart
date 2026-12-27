/// Everything before the main screens: create an account, log in, recover.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backup_page.dart';
import 'developer.dart';
import 'native.dart';
import 'session.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

/// Null when the two passwords are fine.
String? passwordProblem(String a, String b) {
  if (a.length < 8) return 'Use at least 8 characters.';
  if (a != b) return 'The two passwords are not the same.';
  return null;
}

class PasswordField extends StatefulWidget {
  const PasswordField(this.label, this.controller,
      {super.key, this.onDone, this.pin = false, this.autofocus = false});
  final String label;
  final TextEditingController controller;
  final VoidCallback? onDone;
  final bool pin;
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: widget.controller,
          obscureText: _hidden,
          autofocus: widget.autofocus,
          enableSuggestions: false,
          autocorrect: false,
          keyboardType:
              widget.pin ? TextInputType.number : TextInputType.visiblePassword,
          onSubmitted: (_) => widget.onDone?.call(),
          decoration: InputDecoration(
            labelText: tr(widget.label),
            suffixIcon: IconButton(
              tooltip: tr(_hidden ? 'Show' : 'Hide'),
              icon: Icon(_hidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
      );
}

class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'en', label: Txt('English')),
          ButtonSegment(value: 'bn', label: Txt('বাংলা')),
        ],
        selected: {lang},
        onSelectionChanged: (v) => session.setLang(v.first),
      );
}

/// The centred layout used by all of these screens.
class _GateLayout extends StatelessWidget {
  const _GateLayout(this.title, this.subtitle, this.children);
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: Logo()),
                    const SizedBox(height: 20),
                    Txt(title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Txt(subtitle, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    ...children,
                    const SizedBox(height: 32),
                    const Center(child: LanguageSwitch()),
                    const SizedBox(height: 8),
                    const DeveloperLine(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// Runs a slow login step with a spinner and an error line.
mixin _Working<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> work(Future<void> Function() step) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await step();
    } on NativeError catch (e) {
      if (e.code != 'cancelled') error = e.message;
    }
    if (mounted) setState(() => busy = false);
  }

  Widget button(String label, VoidCallback onPressed) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Txt(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            FilledButton(
              onPressed: busy ? null : onPressed,
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Txt(label),
            ),
          ],
        ),
      );
}

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> with _Working {
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _create() {
    final name = _name.text.trim();
    final problem = name.isEmpty
        ? 'Enter your name.'
        : passwordProblem(_password.text, _again.text);
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    work(() => session.create(name, _password.text));
  }

  @override
  Widget build(BuildContext context) => _GateLayout(
        tr('Welcome to {0}', [appName]),
        'Create your account. It stays on this phone, so you do not need '
            'the internet or an email address.',
        [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: tr('Your name')),
          ),
          PasswordField('Password (8 or more characters)', _password),
          PasswordField('Password again', _again, onDone: _create),
          button('Create account', _create),
          const SizedBox(height: 8),
          TextButton(
              onPressed: busy ? null : () => restoreFromFile(context),
              child: const Txt('I have a backup to restore')),
        ],
      );
}

/// After a new account or a recovery: show the code, then finish setting up.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key});

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  int _step = 0;
  bool _saved = false;

  @override
  Widget build(BuildContext context) => _step == 0
      ? _GateLayout(
          'Save your recovery code',
          'Write it down and keep it away from this phone. It is the only way '
              'in if you forget your password.',
          [
            RecoveryCode(session.newCode),
            const Txt('If you lose both the password and this code, nobody '
                'can open your data, not even the developer.'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Txt('I have saved the code'),
              value: _saved,
              onChanged: (v) => setState(() => _saved = v!),
            ),
            FilledButton(
                onPressed: !_saved
                    ? null
                    : () {
                        store.set('codeSaved', true);
                        setState(() => _step = 1);
                      },
                child: const Txt('Continue')),
          ],
        )
      : _GateLayout(
          'Allow two things',
          'Physical activity lets Amar Din count your steps. Notifications let '
              'it remind you about water, prayers and workouts.',
          [
            FilledButton(
                onPressed: () async {
                  await Native.tryCall<bool>('requestPermissions');
                  session.finish();
                },
                child: const Txt('Allow and start')),
            TextButton(
                onPressed: session.finish, child: const Txt('Not now')),
            const Txt(
                'Next, open Money and tap each account to set its balance.',
                textAlign: TextAlign.center),
          ],
        );
}

class RecoveryCode extends StatelessWidget {
  const RecoveryCode(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            SelectableText(code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2)),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                toast(context, 'Copied. Paste it somewhere safe.');
              },
              icon: const Icon(Icons.copy),
              label: const Txt('Copy'),
            ),
          ]),
        ),
      );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with _Working {
  final _secret = TextEditingController();
  late bool _pin = session.hasPin && session.pinAllowed;

  @override
  void initState() {
    super.initState();
    final ask = !session.langChanged;
    session.langChanged = false;
    if (ask && session.hasBio && session.bioAvailable) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => work(session.unlockBio));
    }
  }

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  void _login() {
    final secret = _secret.text;
    if (secret.isEmpty) return;
    work(() async {
      try {
        await (_pin
            ? session.unlockPin(asciiDigits(secret))
            : session.unlock(secret));
      } on NativeError catch (e) {
        if (_pin && (e.code == 'password' || e.code == 'off')) _pin = false;
        _secret.clear();
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) => _GateLayout(
        'Welcome back',
        _pin ? 'Enter your PIN.' : tr('Enter your password to open {0}.', [appName]),
        [
          PasswordField(_pin ? 'PIN' : 'Password', _secret,
              key: ValueKey(_pin), pin: _pin, onDone: _login),
          button('Log in', _login),
          const SizedBox(height: 8),
          if (session.hasBio && session.bioAvailable)
            OutlinedButton.icon(
                onPressed: busy ? null : () => work(session.unlockBio),
                icon: const Icon(Icons.fingerprint),
                label: const Txt('Use fingerprint or face')),
          if (_pin)
            TextButton(
                onPressed: () => setState(() => _pin = false),
                child: const Txt('Use password')),
          TextButton(
              onPressed:
                  busy ? null : () => openPage(context, const RecoverPage()),
              child: const Txt('Forgot password?')),
        ],
      );
}

class RecoverPage extends StatefulWidget {
  const RecoverPage({super.key});

  @override
  State<RecoverPage> createState() => _RecoverPageState();
}

class _RecoverPageState extends State<RecoverPage> with _Working {
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _recover() {
    final problem = passwordProblem(_password.text, _again.text);
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    work(() => session.recover(_code.text, _password.text));
  }

  @override
  Widget build(BuildContext context) => _GateLayout(
        'Set a new password',
        'Enter the recovery code you saved when you made your account.',
        [
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
                labelText: tr('Recovery code'), hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX'),
          ),
          PasswordField('New password', _password),
          PasswordField('New password again', _again, onDone: _recover),
          button('Set password', _recover),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Txt('Back')),
        ],
      );
}

/// The database file cannot be opened. Nothing is deleted here.
class DamagedPage extends StatefulWidget {
  const DamagedPage({super.key});

  @override
  State<DamagedPage> createState() => _DamagedPageState();
}

class _DamagedPageState extends State<DamagedPage> {
  List<BackupItem> _items = [];

  @override
  void initState() {
    super.initState();
    listBackups().then((v) {
      if (mounted) setState(() => _items = v);
    });
  }

  @override
  Widget build(BuildContext context) => _GateLayout(
        'Your records cannot be opened',
        'The database on this phone is damaged or could not be upgraded. '
            'Restore your latest backup to continue. The damaged file is kept.',
        [
          for (final b in _items.take(5))
            ListTile(
              title: Txt('${fmtDate(b.time)}, ${fmtTime(b.time)}'),
              subtitle: Txt(b.place),
              trailing: const Txt('Restore'),
              onTap: () => restoreBackup(context, b.ref),
            ),
          FilledButton(
              onPressed: () => restoreFromFile(context),
              child: const Txt('Choose a backup file')),
          TextButton(
              onPressed: () async {
                final account = await session.refresh();
                if (account == '') session.restored();
              },
              child: const Txt('Try again')),
        ],
      );
}
