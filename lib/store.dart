/// Every record in the app, with undo, a bin and a change history.
///
/// Records are read from the encrypted database at login and kept in memory.
/// Each change is written straight back; one action is one database
/// transaction, so it is saved completely or not at all.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'native.dart';
import 'util.dart';

final store = Store();

typedef Saver = Future<void> Function(String rows);

Future<void> _saveToVault(String rows) =>
    Native.call<bool>('save', {'rows': rows});

String newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${Random().nextInt(1 << 20).toRadixString(36)}';

class Rec {
  Rec(this.kind, this.id, this.v,
      {required this.created, required this.updated, this.deleted});

  final String kind;
  final String id;
  final Map<String, dynamic> v;
  final DateTime created;
  final DateTime updated;
  final DateTime? deleted; // in the bin since

  String s(String k) => v[k] is String ? v[k] as String : '';
  int i(String k) => v[k] is num ? (v[k] as num).toInt() : 0;
  double d(String k) => v[k] is num ? (v[k] as num).toDouble() : 0;
  bool b(String k) => v[k] == true;
  DateTime at(String k) => DateTime.tryParse(s(k)) ?? created;

  String encode() => jsonEncode({
        'k': kind,
        'id': id,
        'v': v,
        'c': created.toIso8601String(),
        'u': updated.toIso8601String(),
        if (deleted != null) 'x': deleted!.toIso8601String(),
      });

  static Rec? decode(String text) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      return Rec(j['k'] as String, j['id'] as String,
          j['v'] as Map<String, dynamic>,
          created: DateTime.parse(j['c'] as String),
          updated: DateTime.parse(j['u'] as String),
          deleted: j['x'] == null ? null : DateTime.parse(j['x'] as String));
    } catch (_) {
      return null;
    }
  }
}

/// What one action did, so it can be undone.
class Change {
  final before = <(String kind, String id), Rec?>{};
}

/// These changes are listed in Change history.
const auditedKinds = {
  'account', 'tx', 'goal', 'loan', 'bill', 'recon', 'prayer', 'fast', //
  'ramadan', 'exercise', 'sleep', 'weight', 'profile',
};

const _defaults = <String, Object>{
  'waterGoal': 2500,
  'stepGoal': 6000,
  'stepSource': 'phone', // phone, hc, manual
  'waterTimes': [420, 600, 720, 900, 1020, 1200, 1380],
  'workoutTime': 450,
  'walkTime': 990,
  'r_water': true,
  'r_workout': true,
  'r_walk': true,
  'r_prayer': true,
  'r_fast': true,
  'r_tahajjud': false,
  'r_bill': true,
  'privateNotifications': false,
  'hideAmounts': false,
  'autoLock': 60, // seconds
  'budget': 0,
  'city': 'Dhaka',
  'lat': 23.8103,
  'lng': 90.4125,
  'method': 'karachi',
  'hanafi': true,
  'useManual': false,
  'a_spend': true,
  'a_large': true,
  'a_negative': true,
  'a_savings': true,
  'a_recon': true,
  'spendPercent': 30,
  'largeExpense': 500000, // paisa
  'reconDays': 30,
  'codeSaved': false,
};

class Store extends ChangeNotifier {
  Store({Saver? saver}) : _saver = saver ?? _saveToVault;

  final Saver _saver;
  final _all = <String, Map<String, Rec>>{};
  final cache = <String, Object>{}; // worked-out totals, cleared on change

  /// Records in the database that could not be read.
  int unreadable = 0;

  /// True when the last save failed. The app shows a warning.
  bool saveFailed = false;

  VoidCallback? onChanged; // refreshes reminders

  Change? _open;
  final _rows = <(String, String), Rec?>{};
  Future<void> _saving = Future.value();

  // ---------- reading ----------

  Iterable<Rec> all(String kind) =>
      (_all[kind]?.values ?? const <Rec>[]).where((r) => r.deleted == null);

  Iterable<Rec> get everything => _all.values.expand((m) => m.values);

  Iterable<Rec> get bin =>
      everything.where((r) => r.deleted != null && r.kind != 'audit');

  Rec? get(String kind, String id) {
    final r = _all[kind]?[id];
    return r == null || r.deleted != null ? null : r;
  }

  /// Also finds records in the bin.
  Rec? find(String kind, String id) => _all[kind]?[id];

  T setting<T>(String k) {
    final v = get('settings', 'app')?.v[k] ?? _defaults[k];
    if (T == double && v is num) return v.toDouble() as T;
    return v as T;
  }

  Map<String, int> intMap(String k) {
    final v = get('settings', 'app')?.v[k];
    if (v is! Map) return {};
    return v.map((a, b) => MapEntry(a as String, (b as num).toInt()));
  }

  List<int> get waterTimes =>
      (setting<List<dynamic>>('waterTimes')).cast<int>().toList()..sort();

  String get userName => get('profile', 'me')?.s('name') ?? '';

  // ---------- changing ----------

  /// Groups several changes into one saved, undoable action.
  Change run(void Function() edit) {
    if (_open != null) {
      edit();
      return _open!;
    }
    final change = _open = Change();
    try {
      edit();
    } finally {
      _open = null;
      _finish();
    }
    return change;
  }

  void put(String kind, String id, Map<String, dynamic> v, {String? reason}) =>
      run(() {
        final old = _all[kind]?[id];
        final now = DateTime.now();
        _set(
            old,
            Rec(kind, id, Map.of(v),
                created: old?.created ?? now, updated: now),
            old == null || old.deleted != null ? 'Added' : 'Changed',
            reason);
      });

  /// Changes some fields and keeps the others.
  void patch(String kind, String id, Map<String, dynamic> v,
          {String? reason}) =>
      put(kind, id, {...?get(kind, id)?.v, ...v}, reason: reason);

  void set(String key, Object value) =>
      patch('settings', 'app', {key: value});

  /// Moves a record to the bin.
  void remove(Rec r) => run(() => _set(r, _copy(r, deleted: DateTime.now()),
      'Deleted', null));

  void restore(Rec r) => run(() => _set(r, _copy(r), 'Restored', null));

  /// Deletes a record in the bin for good.
  void purge(Rec r) => run(() {
        _all[r.kind]?.remove(r.id);
        _rows[(r.kind, r.id)] = null;
        _audit('Deleted forever', r, null, null);
      });

  void undo(Change c) => run(() {
        c.before.forEach((key, old) {
          final now = _all[key.$1]?[key.$2];
          if (now == null || now.kind == 'audit') return;
          _set(
              now,
              old == null
                  ? _copy(now, deleted: DateTime.now())
                  : _copy(old, deleted: old.deleted),
              'Undone',
              null);
        });
      });

  Rec _copy(Rec r, {DateTime? deleted}) => Rec(r.kind, r.id, r.v,
      created: r.created, updated: DateTime.now(), deleted: deleted);

  void _set(Rec? old, Rec now, String action, String? reason) {
    final key = (now.kind, now.id);
    _open?.before.putIfAbsent(key, () => old);
    _all.putIfAbsent(now.kind, () => {})[now.id] = now;
    _rows[key] = now;
    if (auditedKinds.contains(now.kind)) {
      _audit(action, now, old?.v, reason);
    }
  }

  void _audit(String action, Rec r, Map<String, dynamic>? before,
      String? reason) {
    final now = DateTime.now();
    Map<String, dynamic>? clean(Map<String, dynamic>? v) =>
        v == null ? null : ({...v}..remove('photo'));
    final a = Rec(
        'audit',
        newId(),
        {
          'action': action,
          'kind': r.kind,
          'of': r.id,
          'by': userName,
          'before': clean(before),
          'after': action.startsWith('Deleted') ? null : clean(r.v),
          if (reason != null) 'reason': reason,
        },
        created: now,
        updated: now);
    _all.putIfAbsent('audit', () => {})[a.id] = a;
    _rows[('audit', a.id)] = a;
  }

  void _finish() {
    cache.clear();
    if (_rows.isNotEmpty) {
      final rows = jsonEncode([
        for (final e in _rows.entries)
          ['${e.key.$1}/${e.key.$2}', e.value?.encode()]
      ]);
      _rows.clear();
      _saving = _saving.then((_) async {
        try {
          await _saver(rows);
        } catch (_) {
          saveFailed = true;
          notifyListeners();
        }
      });
    }
    notifyListeners();
    onChanged?.call();
  }

  /// Completes when everything so far has been written.
  Future<void> saved() => _saving;

  void refreshScreen() {
    cache.clear();
    notifyListeners();
  }

  // ---------- login and logout ----------

  void load(List<String> rows, int bad) {
    _all.clear();
    cache.clear();
    saveFailed = false;
    unreadable = bad;
    for (final text in rows) {
      final r = Rec.decode(text);
      if (r == null) {
        unreadable++;
      } else {
        _all.putIfAbsent(r.kind, () => {})[r.id] = r;
      }
    }
    // Empty the bin after 30 days.
    final limit = DateTime.now().subtract(const Duration(days: 30));
    final old = bin.where((r) => r.deleted!.isBefore(limit)).toList();
    if (old.isNotEmpty) {
      run(() {
        for (final r in old) {
          purge(r);
        }
      });
    }
    notifyListeners();
  }

  void clear() {
    _all.clear();
    cache.clear();
    unreadable = 0;
  }

  /// The records a new account starts with.
  void firstSetup(String name) => run(() {
        put('profile', 'me', {'name': name});
        const accounts = ['bKash', 'Nagad', 'Rocket', 'Cash', 'Bank', 'Savings'];
        for (var i = 0; i < accounts.length; i++) {
          put('account', accounts[i].toLowerCase(),
              {'name': accounts[i], 'opening': 0, 'order': i});
        }
        const exercises = [
          ('pushup', 'Push-ups', 'reps', 20, 5),
          ('situp', 'Sit-ups', 'reps', 20, 5),
          ('squat', 'Squats', 'reps', 20, 5),
          ('run', 'Run', 'km', 2, 0.5),
          ('plank', 'Plank', 'sec', 60, 15),
        ];
        for (final (id, title, unit, goal, step) in exercises) {
          put('exercise', id,
              {'name': title, 'unit': unit, 'goal': goal, 'step': step});
        }
        // Expected date only. The user corrects it after the moon sighting.
        put('ramadan', '2027', {'start': '2027-02-09', 'days': 30});
        set('startDate', dayKey(DateTime.now()));
      });
}
