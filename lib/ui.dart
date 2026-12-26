/// Shared widgets and dialogs.
library;

import 'package:flutter/material.dart';

import 'util.dart';
import 'lang.dart';

class Panel extends StatelessWidget {
  const Panel({super.key, this.title, this.action, required this.children});
  final String? title;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                        child: Txt(title!,
                            style: Theme.of(context).textTheme.titleMedium)),
                    if (action != null) action!,
                  ]),
                ),
              ...children,
            ],
          ),
        ),
      );
}

class ProgressRow extends StatelessWidget {
  const ProgressRow(
      {super.key,
      required this.label,
      required this.text,
      required this.value,
      this.color});
  final String label;
  final String text;
  final double value; // 0..1, more is allowed
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Txt(label)),
              const SizedBox(width: 8),
              Txt(text, style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: value.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: color,
            ),
          ],
        ),
      );
}

/// Text in the chosen language. Words without a translation, such as names
/// the user typed, are shown as they are.
class Txt extends StatelessWidget {
  const Txt(this.text,
      {super.key,
      this.style,
      this.textAlign,
      this.maxLines,
      this.softWrap,
      this.overflow});
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool? softWrap;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(tr(text),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      softWrap: softWrap,
      overflow: overflow);
}

/// Simple bar chart. Tap a bar to read its value.
class Bars extends StatelessWidget {
  const Bars(
      {super.key, required this.values, required this.labels, required this.tips, this.max});
  final List<double> values;
  final List<String> labels;
  final List<String> tips;
  final double? max;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var top = max ?? 0;
    for (final v in values) {
      if (v > top) top = v;
    }
    return SizedBox(
      height: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Tooltip(
                message: tips[i],
                triggerMode: TooltipTriggerMode.tap,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: top <= 0 ? 2 : 2 + 98 * values[i] / top,
                      margin: EdgeInsets.symmetric(
                          horizontal: values.length > 12 ? 1 : 5),
                      decoration: BoxDecoration(
                        color: values[i] > 0
                            ? scheme.primary
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    SizedBox(
                      height: 20,
                      child: Txt(labels[i],
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: const TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bars for the last seven days.
class WeekBars extends StatelessWidget {
  const WeekBars(
      {super.key, required this.valueOn, required this.unit, this.goal});
  final num Function(DateTime day) valueOn;
  final String unit;
  final double? goal;

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final days = [for (var i = 6; i >= 0; i--) addDays(today, -i)];
    return Bars(
      values: [for (final d in days) valueOn(d).toDouble()],
      labels: [for (final d in days) dayNames[d.weekday - 1]],
      tips: [for (final d in days) '${fmtDate(d)}: ${fmtNum(valueOn(d))} ${tr(unit)}'],
      max: goal,
    );
  }
}

void toast(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Txt(text)));

Future<bool> confirm(BuildContext context, String title, String body,
        String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Txt(title),
        content: Txt(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Txt('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: Txt(action)),
        ],
      ),
    ) ??
    false;

Future<String?> askText(BuildContext context, String title,
    {String initial = '', String? hint, bool number = false}) {
  final field = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Txt(title),
      content: TextField(
        controller: field,
        autofocus: true,
        decoration: InputDecoration(hintText: hint == null ? null : tr(hint)),
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        onSubmitted: (v) => Navigator.pop(c, v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Txt('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, field.text.trim()),
            child: const Txt('Save')),
      ],
    ),
  );
}

/// Asks for a number. Null when cancelled or not a valid number.
Future<double?> askNumber(BuildContext context, String title,
    {num? initial, String? hint, double min = 0}) async {
  final text = await askText(context, title,
      initial: initial == null ? '' : fmtNum(initial),
      hint: hint,
      number: true);
  if (text == null) return null;
  final v = parseNum(text);
  if (v == null || v < min) {
    if (context.mounted) toast(context, 'Please enter a valid number.');
    return null;
  }
  return v;
}

Future<int?> askTime(BuildContext context, int minutes) async {
  final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60));
  return t == null ? null : t.hour * 60 + t.minute;
}
