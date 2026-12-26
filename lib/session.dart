/// Login state, auto-lock and live steps.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'health.dart';
import 'lang.dart';
import 'native.dart';
import 'reminders.dart';
import 'store.dart';

final session = Session();

enum Stage { loading, welcome, setup, locked, damaged, open }

class Session extends ChangeNotifier with WidgetsBindingObserver {
  Stage stage = Stage.loading;
  String theme = 'system';
  bool secure = true;
  bool hasPin = false;
  bool hasBio = false;
  bool bioAvailable = false;

  /// A PIN is enough after an auto-lock, but not when the app starts.
  bool pinAllowed = false;

  /// The login screen was only redrawn, so it must not ask for a fingerprint.
  bool langChanged = false;

  String newCode = ''; // recovery code waiting to be shown

  Timer? _timer;
  Timer? _sync;
  DateTime _leftAt = DateTime.now();
  DateTime _touchedAt = DateTime.now();
  int _minute = -1;
  bool _busy = false;

  ThemeMode get themeMode => switch (theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    store.onChanged = () {
      // Wait a moment, so walking does not rebuild reminders at every step.
      _sync?.cancel();
      _sync = Timer(const Duration(seconds: 3), () {
        if (stage == Stage.open) syncReminders();
      });
    };
    final account = await refresh();
    _go(switch (account) {
      'none' => Stage.welcome,
      'damaged' => Stage.damaged,
      _ => Stage.locked,
    });
  }

  /// Reads the choices kept outside the vault. Returns the account state.
  Future<String> refresh() async {
    final s = asMap(await Native.tryCall<Object>('status'));
    theme = s['theme'] as String? ?? 'system';
    lang = s['lang'] as String? ?? lang;
    secure = s['secure'] as bool? ?? true;
    hasPin = s['pin'] as bool? ?? false;
    hasBio = s['bio'] as bool? ?? false;
    bioAvailable = s['bioAvailable'] as bool? ?? false;
    notifyListeners();
    return s['account'] as String? ?? 'damaged';
  }

  void _go(Stage s) {
    stage = s;
    notifyListeners();
  }

  // ---------- coming in ----------

  Future<void> create(String name, String password) async {
    newCode = await Native.call<String>('create', {'password': password});
    store.load([], 0);
    store.firstSetup(name);
    await store.saved();
    _go(Stage.setup);
  }

  Future<void> unlock(String password) async =>
      _enter(await Native.call<Object>('unlock', {'password': password}));

  Future<void> unlockPin(String pin) async =>
      _enter(await Native.call<Object>('unlockPin', {'pin': pin}));

  Future<void> unlockBio() async =>
      _enter(await Native.call<Object>('unlockBio'));

  /// Sets a new password with the recovery code, then shows the next code.
  Future<void> recover(String code, String password) async {
    newCode = await Native.call<String>(
        'recover', {'code': code, 'password': password});
    final data = asMap(await Native.call<Object>('load'));
    store.load((data['rows'] as List).cast<String>(), data['bad'] as int);
    store.set('codeSaved', false);
    _go(Stage.setup);
  }

  void _enter(Object answer) {
    final data = asMap(answer);
    store.load((data['rows'] as List).cast<String>(), data['bad'] as int);
    finish();
  }

  /// Opens the main screens.
  void finish() {
    newCode = '';
    pinAllowed = true;
    _touchedAt = DateTime.now();
    refresh();
    _go(Stage.open);
    _startTimer();
    syncReminders();
    readHealthConnect();
    Native.tryCall<bool>('dailyBackup');
  }

  // ---------- going out ----------

  Future<void> lock() async {
    if (stage != Stage.open) return;
    _timer?.cancel();
    _go(Stage.locked);
    await store.saved();
    if (stage != Stage.locked) return;
    store.clear();
    await Native.tryCall<void>('lock');
  }

  /// After a restore the vault holds another account's records.
  Future<void> restored() async {
    _timer?.cancel();
    pinAllowed = false;
    _go(Stage.locked);
    store.clear();
    await refresh();
  }

  void touched() => _touchedAt = DateTime.now();

  int get _limit => store.setting<int>('autoLock');

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (stage != Stage.open) {
      if (state == AppLifecycleState.resumed) Native.away = false;
      return;
    }
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
      _timer?.cancel();
      syncReminders();
    } else if (state == AppLifecycleState.resumed) {
      final gone = DateTime.now().difference(_leftAt).inSeconds;
      // A file picker or phone setting gets five minutes.
      final limit = Native.away && _limit < 300 ? 300 : _limit;
      Native.away = false;
      _touchedAt = DateTime.now();
      if (gone >= limit) {
        lock();
      } else {
        _startTimer();
        syncReminders();
        readHealthConnect();
      }
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    _tick();
  }

  /// Live steps, the prayer countdown, and locking an unattended phone.
  Future<void> _tick() async {
    final idle = DateTime.now().difference(_touchedAt).inSeconds;
    if (idle > (_limit < 300 ? 300 : _limit)) {
      lock();
      return;
    }
    if (_busy) return;
    _busy = true;
    final raw = await Native.tryCall<String>('steps');
    _busy = false;
    if (stage != Stage.open) return;
    if (raw != null) store.mergeSteps('phone', _counts(jsonDecode(raw)));
    final minute = DateTime.now().minute;
    if (minute != _minute) {
      _minute = minute;
      store.refreshScreen();
    }
  }

  Future<void> readHealthConnect() async {
    final raw = await Native.tryCall<Object>('healthConnect');
    if (stage == Stage.open) store.mergeSteps('hc', _counts(raw));
  }

  Map<String, int> _counts(Object? raw) =>
      asMap(raw).map((k, v) => MapEntry(k, (v as num).toInt()));

  // ---------- choices ----------

  Future<void> setTheme(String t) async {
    theme = t;
    notifyListeners();
    await Native.tryCall<bool>('setTheme', {'theme': t});
  }

  /// Changes the language of the screens, reminders and notifications.
  Future<void> setLang(String l) async {
    if (l == lang) return;
    lang = l;
    langChanged = stage == Stage.locked;
    notifyListeners();
    await Native.tryCall<bool>('setLang', {'lang': l});
    if (stage == Stage.open) await syncReminders();
  }

  Future<void> setSecure(bool on) async {
    await Native.tryCall<bool>('setSecure', {'on': on});
    await refresh();
  }
}
