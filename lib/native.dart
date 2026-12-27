/// Calls into the Kotlin code: vault, backups, reminders, sensors, files.
library;

import 'package:flutter/services.dart';
import 'lang.dart';

class NativeError implements Exception {
  NativeError(this.code, this.wait);

  /// wrong, wait, password, off, cancelled, damaged, notbackup, failed...
  final String code;
  final Duration wait;

  String get message => switch (code) {
        'wrong' => wait > Duration.zero
            ? tr('That is not right. Try again in {0} seconds.', [wait.inSeconds])
            : 'That is not right. Please try again.',
        'wait' => tr('Too many tries. Wait {0} seconds.', [wait.inSeconds + 1]),
        'password' => 'Too many wrong PINs. Use your password.',
        'off' => 'This is not available. Use your password.',
        'cancelled' => 'Cancelled.',
        'damaged' => 'This file is damaged.',
        'notbackup' => 'That is not an Amar Din backup.',
        'backup' => 'The backup failed. Check the backup folder.',
        'permission' => 'Allow location, then tap again.',
        'nolocation' => 'The phone has no location yet. Choose a city instead.',
        'locked' => 'The app is locked.',
        _ => 'Something went wrong. Please try again.',
      };
}

class Native {
  static const _channel = MethodChannel('amardin/native');

  /// True while a file picker or phone setting covers the app, so coming
  /// back from it does not lock the app.
  static bool away = false;

  /// Throws [NativeError] when it fails.
  static Future<T> call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args) as T;
    } on PlatformException catch (e) {
      final wait = e.details is int ? e.details as int : 0;
      throw NativeError(e.code, Duration(milliseconds: wait));
    } on MissingPluginException {
      throw NativeError('failed', Duration.zero);
    }
  }

  /// Null when it fails.
  static Future<T?> tryCall<T>(String method,
      [Map<String, Object?>? args]) async {
    try {
      return await call<T?>(method, args);
    } on NativeError {
      return null;
    }
  }

  /// For calls that open another screen. Null when cancelled.
  static Future<T?> visit<T>(String method, [Map<String, Object?>? args]) {
    away = true;
    return call<T?>(method, args);
  }
}

Map<String, dynamic> asMap(Object? o) =>
    o is Map ? Map<String, dynamic>.from(o) : {};
