/// English and Bangla. The English text is the key; bangla.dart holds the rest.
library;

import 'bangla.dart';

/// 'en' or 'bn'. Changed with session.setLang.
String lang = 'en';

const _bn = '০১২৩৪৫৬৭৮৯';

/// The text in the chosen language, with {0}, {1}... filled in. Numbers get
/// the digits of that language. Unknown text comes back unchanged.
String tr(String text, [List<Object> args = const []]) {
  final t = lang == 'bn' ? bangla[text] ?? text : text;
  if (args.isEmpty) return t;
  return t.replaceAllMapped(RegExp(r'\{(\d)\}'), (m) {
    final v = args[int.parse(m[1]!)];
    return v is num ? digits(v) : '$v';
  });
}

String digits(Object v) => lang == 'bn'
    ? '$v'.replaceAllMapped(RegExp('[0-9]'), (m) => _bn[int.parse(m[0]!)])
    : '$v';

String asciiDigits(String text) =>
    text.replaceAllMapped(RegExp('[$_bn]'), (m) => '${_bn.indexOf(m[0]!)}');
