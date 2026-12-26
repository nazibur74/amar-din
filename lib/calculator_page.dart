import 'package:flutter/material.dart';

import 'money_page.dart';
import 'util.dart';
import 'ui.dart';

/// Opened on its own, or with [pick] to send the answer back to a form.
class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key, this.pick = false});
  final bool pick;

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  static const _keys = [
    ['C', '(', ')', '÷'],
    ['7', '8', '9', '×'],
    ['4', '5', '6', '-'],
    ['1', '2', '3', '+'],
    ['%', '0', '.', '⌫'],
  ];
  String _sum = '';

  void _press(String k) => setState(() {
        if (k == 'C') {
          _sum = '';
        } else if (k == '⌫') {
          if (_sum.isNotEmpty) _sum = _sum.substring(0, _sum.length - 1);
        } else {
          _sum += k;
        }
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final answer = _sum.isEmpty ? null : calculate(_sum);
    final usable = answer != null && answer > 0 && answer < 1e12;

    return Scaffold(
      appBar: AppBar(title: const Txt('Calculator')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Expanded(
              flex: 2,
              child: SingleChildScrollView(
                reverse: true,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Txt(_sum.isEmpty ? '0' : _sum,
                          textAlign: TextAlign.right,
                          style: theme.textTheme.headlineMedium),
                      Txt(answer == null ? '' : '= ${fmtNum(answer)}',
                          textAlign: TextAlign.right,
                          style: theme.textTheme.headlineSmall
                              ?.copyWith(color: theme.colorScheme.primary)),
                    ],
                  ),
                ),
              ),
            ),
            for (final row in _keys)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final k in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero),
                            onPressed: () => _press(k),
                            child:
                                Txt(k, style: const TextStyle(fontSize: 22)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            if (widget.pick)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                    onPressed:
                        usable ? () => Navigator.pop(context, answer) : null,
                    child: const Txt('Use this amount')),
              )
            else
              Row(children: [
                Expanded(
                    child: FilledButton(
                        onPressed: usable
                            ? () => showTxSheet(context, 'income',
                                amount: answer)
                            : null,
                        child: const Txt('Add as money'))),
                const SizedBox(width: 8),
                Expanded(
                    child: OutlinedButton(
                        onPressed: usable
                            ? () => showTxSheet(context, 'expense',
                                amount: answer)
                            : null,
                        child: const Txt('Add as expense'))),
              ]),
          ]),
        ),
      ),
    );
  }
}
