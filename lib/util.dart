/// Small date, money and calculator helpers (no Flutter imports, easy to test).
library;

import 'lang.dart';

String _two(int n) => n.toString().padLeft(2, '0');

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
String dayKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// Weeks start on Saturday.
DateTime weekStart(DateTime d) => addDays(d, -((d.weekday + 1) % 7));

const monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String fmtDate(DateTime d) => '${tr(dayNames[d.weekday - 1])}, '
    '${digits(d.day)} ${tr(monthNames[d.month - 1])} ${digits(d.year)}';

String fmtMinutes(int m) {
  final h = (m ~/ 60) % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return digits('$h12:${_two(m % 60)} ${h < 12 ? 'AM' : 'PM'}');
}

String fmtTime(DateTime d) => fmtMinutes(d.hour * 60 + d.minute);

String fmtLeft(Duration d) {
  final m = d.inMinutes;
  return m >= 60 ? tr('{0}h {1}m', [m ~/ 60, m % 60]) : tr('{0}m', [m]);
}

/// 12.0 -> "12", 2.5 -> "2.5", in the digits of the chosen language.
String fmtNum(num n) => digits(plainNum(n));

/// Always 0-9, for exported files.
String plainNum(num n) {
  if (n == n.roundToDouble()) return n.round().toString();
  return n
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Money is stored as whole paisa so totals never drift. Uses lakh grouping.
String fmtMoney(int paisa) {
  final a = paisa.abs();
  var whole = (a ~/ 100).toString();
  if (whole.length > 3) {
    final last = whole.substring(whole.length - 3);
    final rest = whole
        .substring(0, whole.length - 3)
        .replaceAllMapped(RegExp(r'\B(?=(\d{2})+$)'), (_) => ',');
    whole = '$rest,$last';
  }
  final frac = a % 100 == 0 ? '' : '.${_two(a % 100)}';
  return digits('${paisa < 0 ? '-' : ''}৳$whole$frac');
}

/// Reads a typed number. Accepts commas and Bangla digits.
double? parseNum(String text) {
  final v = double.tryParse(asciiDigits(text.trim().replaceAll(',', '')));
  return v == null || !v.isFinite || v.abs() > 1e12 ? null : v;
}

int toPaisa(double taka) => (taka * 100).round();

/// Evaluates + - × ÷ ( ) and %. Returns null when the sum is not complete.
/// 200+10% means 220, like a phone calculator.
double? calculate(String input) {
  try {
    final v = _Parser(input.replaceAll('×', '*').replaceAll('÷', '/')).run();
    return v.isFinite ? v : null;
  } on FormatException {
    return null;
  }
}

class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;
  bool _percentOnly = false;

  String get _c => i < s.length ? s[i] : '';

  double run() {
    final v = _sum();
    if (i != s.length) throw const FormatException();
    return v;
  }

  double _sum() {
    var v = _product();
    while (_c == '+' || _c == '-') {
      final plus = _c == '+';
      i++;
      var r = _product();
      if (_percentOnly) r = v * r;
      v = plus ? v + r : v - r;
    }
    _percentOnly = false;
    return v;
  }

  double _product() {
    var v = _factor();
    var percent = _percentOnly;
    while (_c == '*' || _c == '/') {
      final times = _c == '*';
      i++;
      final r = _factor();
      v = times ? v * r : v / r;
      percent = false;
    }
    _percentOnly = percent;
    return v;
  }

  double _factor() {
    if (_c == '-') {
      i++;
      return -_factor();
    }
    double v;
    if (_c == '(') {
      i++;
      v = _sum();
      if (_c != ')') throw const FormatException();
      i++;
    } else {
      final start = i;
      while (_c.isNotEmpty && '0123456789.'.contains(_c)) {
        i++;
      }
      v = double.parse(s.substring(start, i));
    }
    _percentOnly = false;
    while (_c == '%') {
      i++;
      v /= 100;
      _percentOnly = true;
    }
    return v;
  }
}
