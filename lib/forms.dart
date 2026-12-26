/// One form sheet used for every kind of record.
library;

import 'package:flutter/material.dart';

import 'calculator_page.dart';
import 'util.dart';
import 'lang.dart';
import 'ui.dart';

enum FieldType { text, money, number, date, moment, choice }

/// Values: text and choice give a String, money whole paisa, number a double,
/// date and moment a DateTime. An empty optional number or money gives 0.
class Field {
  const Field(this.key, this.label, this.type,
      {this.initial,
      this.options = const {},
      this.optional = false,
      this.hint,
      this.min = 0,
      this.max = 1e12,
      this.last});
  final String key;
  final String label;
  final FieldType type;
  final Object? initial;
  final Map<String, String> options;
  final bool optional;
  final String? hint;
  final double min; // taka for money
  final double max;
  final DateTime? last; // latest date allowed
}

/// [check] returns a problem to show, or null when the values are fine.
Future<Map<String, dynamic>?> showForm(
  BuildContext context,
  String title,
  List<Field> fields, {
  String? Function(Map<String, dynamic> v)? check,
  String action = 'Save',
}) =>
    showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _FormSheet(title, fields, check, action),
    );

class _FormSheet extends StatefulWidget {
  const _FormSheet(this.title, this.fields, this.check, this.action);
  final String title;
  final List<Field> fields;
  final String? Function(Map<String, dynamic>)? check;
  final String action;

  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  final _text = <String, TextEditingController>{};
  final _value = <String, Object?>{};
  final _errors = <String, String>{};
  String? _problem;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final i = f.initial;
      switch (f.type) {
        case FieldType.text:
          _text[f.key] = TextEditingController(text: i as String? ?? '');
        case FieldType.money:
          _text[f.key] = TextEditingController(
              text: i == null ? '' : fmtNum((i as int) / 100));
        case FieldType.number:
          _text[f.key] =
              TextEditingController(text: i == null ? '' : fmtNum(i as num));
        case FieldType.date || FieldType.moment:
          _value[f.key] = i ?? DateTime.now();
        case FieldType.choice:
          _value[f.key] = i ?? (f.optional ? '' : f.options.keys.first);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final out = <String, dynamic>{};
    _errors.clear();
    for (final f in widget.fields) {
      final text = _text[f.key]?.text.trim() ?? '';
      switch (f.type) {
        case FieldType.text:
          if (text.isEmpty && !f.optional) _errors[f.key] = tr('Please fill this in');
          out[f.key] = text;
        case FieldType.money || FieldType.number:
          final n = text.isEmpty && f.optional ? 0.0 : parseNum(text);
          if (n == null) {
            _errors[f.key] = tr('Enter a number');
          } else if (n < f.min || n > f.max) {
            _errors[f.key] = f.max >= 1e12
                ? tr('Enter {0} or more', [fmtNum(f.min)])
                : tr('Enter {0} to {1}', [fmtNum(f.min), fmtNum(f.max)]);
          } else {
            out[f.key] = f.type == FieldType.money ? toPaisa(n) : n;
          }
        case FieldType.date || FieldType.moment || FieldType.choice:
          out[f.key] = _value[f.key];
      }
    }
    _problem = _errors.isEmpty ? widget.check?.call(out) : null;
    if (_errors.isEmpty && _problem == null) {
      Navigator.pop(context, out);
    } else {
      setState(() {});
    }
  }

  Future<void> _pickDate(Field f) async {
    final now = DateTime.now();
    final old = _value[f.key] as DateTime;
    final last = f.last ?? DateTime(2100);
    final d = await showDatePicker(
        context: context,
        initialDate: old.isAfter(last) ? last : old,
        firstDate: DateTime(2000),
        lastDate: last);
    if (d == null || !mounted) return;
    var time = TimeOfDay.fromDateTime(f.type == FieldType.moment ? old : now);
    if (f.type == FieldType.moment) {
      final t = await showTimePicker(context: context, initialTime: time);
      if (t == null || !mounted) return;
      time = t;
    }
    setState(() => _value[f.key] =
        DateTime(d.year, d.month, d.day, time.hour, time.minute));
  }

  Widget _field(Field f) {
    switch (f.type) {
      case FieldType.text || FieldType.money || FieldType.number:
        final money = f.type == FieldType.money;
        return TextField(
          controller: _text[f.key],
          textCapitalization: f.type == FieldType.text
              ? TextCapitalization.sentences
              : TextCapitalization.none,
          keyboardType: f.type == FieldType.text
              ? TextInputType.text
              : TextInputType.numberWithOptions(
                  decimal: true, signed: f.min < 0),
          decoration: InputDecoration(
            labelText: f.optional
                ? tr('{0} (optional)', [tr(f.label)])
                : tr(f.label),
            hintText: f.hint == null ? null : tr(f.hint!),
            errorText: _errors[f.key],
            prefixText: money ? '৳ ' : null,
            suffixIcon: !money
                ? null
                : IconButton(
                    tooltip: tr('Calculator'),
                    icon: const Icon(Icons.calculate_outlined),
                    onPressed: () async {
                      final v = await Navigator.push<double>(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const CalculatorPage(pick: true)));
                      if (v != null && mounted) _text[f.key]!.text = fmtNum(v);
                    }),
          ),
        );
      case FieldType.date || FieldType.moment:
        final d = _value[f.key] as DateTime;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Txt(f.label),
          subtitle: Txt(f.type == FieldType.date
              ? fmtDate(d)
              : '${fmtDate(d)}, ${fmtTime(d)}'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _pickDate(f),
        );
      case FieldType.choice:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Txt(f.label, style: Theme.of(context).textTheme.labelLarge),
          Wrap(spacing: 8, children: [
            if (f.optional)
              ChoiceChip(
                  label: const Txt('None'),
                  selected: _value[f.key] == '',
                  onSelected: (_) => setState(() => _value[f.key] = '')),
            for (final e in f.options.entries)
              ChoiceChip(
                  label: Txt(e.value),
                  selected: _value[f.key] == e.key,
                  onSelected: (_) => setState(() => _value[f.key] = e.key)),
          ]),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Txt(widget.title, style: Theme.of(context).textTheme.titleLarge),
            for (final f in widget.fields)
              Padding(
                  padding: const EdgeInsets.only(top: 14), child: _field(f)),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Txt(_problem!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: Txt(widget.action)),
          ],
        ),
      );
}
