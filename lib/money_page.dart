import 'package:flutter/material.dart';

import 'forms.dart';
import 'home_page.dart';
import 'money.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

Map<String, String> accountOptions() =>
    {for (final a in store.accounts) a.id: a.s('name')};

/// Adds or edits an income, expense or transfer.
Future<void> showTxSheet(BuildContext context, String type,
    {double? amount, Rec? edit}) async {
  final accounts = accountOptions();
  if (edit != null) {
    // Keep an archived account available while editing its old entries.
    for (final id in [edit.s('account'), edit.s('to')]) {
      if (id.isNotEmpty) accounts.putIfAbsent(id, () => store.accountName(id));
    }
  }
  final transfer = type == 'transfer';
  if (accounts.length < (transfer ? 2 : 1)) {
    toast(context, 'Add an account first.');
    return;
  }
  final categories = type == 'income' ? incomeCategories : expenseCategories;
  final v = await showForm(
    context,
    switch ((edit == null, type)) {
      (true, 'income') => 'Add money',
      (false, 'income') => 'Edit money',
      (true, 'expense') => 'Add expense',
      (false, 'expense') => 'Edit expense',
      (true, _) => 'Add transfer',
      (false, _) => 'Edit transfer',
    },
    [
      Field('amount', 'Amount', FieldType.money,
          initial: edit?.i('amount') ?? (amount == null ? null : toPaisa(amount)),
          min: 0.01),
      Field('account', transfer ? 'From' : 'Account', FieldType.choice,
          options: accounts, initial: edit?.s('account')),
      if (transfer) ...[
        Field('to', 'To', FieldType.choice,
            options: accounts, initial: edit?.s('to') ?? accounts.keys.elementAt(1)),
        Field('fee', 'Fee', FieldType.money,
            initial: (edit?.i('fee') ?? 0) == 0 ? null : edit!.i('fee'),
            optional: true),
      ] else
        Field('category', 'Category', FieldType.choice, options: {
          for (final c in categories) c: c,
          if (edit != null) edit.s('category'): edit.s('category'),
        }, initial: edit?.s('category')),
      Field('note', 'Note', FieldType.text,
          optional: true, initial: edit?.s('note')),
      Field('date', 'Date', FieldType.date,
          initial: edit?.at('date'), last: DateTime.now()),
    ],
    check: (v) => transfer && v['account'] == v['to']
        ? 'Choose two different accounts.'
        : null,
  );
  if (v == null || !context.mounted) return;
  final date = v['date'] as DateTime;
  final twin = store.similarTx(
      type, v['account'] as String, v['amount'] as int, date,
      except: edit?.id);
  if (twin != null) {
    final yes = await confirm(
        context,
        'Are you sure?',
        tr('A similar transaction already exists: {0} at {1}.',
            [fmtMoney(twin.i('amount')), fmtTime(twin.at('date'))]),
        'Save anyway');
    if (!yes || !context.mounted) return;
  }
  act(
      context,
      edit == null ? 'Saved' : 'Changed',
      () => store.saveTx(edit?.id,
          type: type,
          account: v['account'] as String,
          amount: v['amount'] as int,
          date: date,
          to: v['to'] as String? ?? '',
          fee: v['fee'] as int? ?? 0,
          category: v['category'] as String? ?? '',
          note: v['note'] as String));
}

/// Compares the recorded balance with the real one.
Future<void> showReconcile(BuildContext context, Rec account) async {
  final recorded = store.balance(account.id);
  final v = await showForm(context, tr('Check {0}', [tr(account.s('name'))]), [
    const Field('actual', 'Real balance now', FieldType.money,
        min: -1e12, hint: 'As shown by the bank or wallet'),
  ], action: 'Compare');
  if (v == null || !context.mounted) return;
  final actual = v['actual'] as int;
  final gap = actual - recorded;
  if (gap == 0) {
    store.reconcile(account.id, actual, 'Matched');
    toast(context, 'The balances match.');
    return;
  }
  final reason = await showForm(
      context,
      tr('Difference {0}', [fmtMoney(gap)]),
      [
        const Field('reason', 'Reason for the correction', FieldType.text,
            hint: 'For example: forgot a cash-out charge'),
      ],
      action: tr('Correct to {0}', [fmtMoney(actual)]));
  if (reason == null || !context.mounted) return;
  act(context, tr('Corrected by {0}', [fmtMoney(gap)]),
      () => store.reconcile(account.id, actual, reason['reason'] as String));
}

class MoneyPage extends StatelessWidget {
  MoneyPage({super.key});

  Future<void> _addAccount(BuildContext context) async {
    final v = await showForm(context, 'New account', const [
      Field('name', 'Name', FieldType.text, hint: 'For example: Upay, DPS, Gold'),
      Field('opening', 'Money in it now', FieldType.money,
          min: -1e12, optional: true),
    ]);
    if (v == null || !context.mounted) return;
    act(context, 'Account added',
        () => store.put('account', newId(), {...v, 'order': store.accounts.length}));
  }

  Future<void> _account(BuildContext context, Rec a) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Txt(a.s('name')),
              subtitle: Txt(fmtMoney(store.balance(a.id)))),
          for (final (id, icon, label) in const [
            ('check', Icons.fact_check_outlined, 'Check against the real balance'),
            ('opening', Icons.flag_outlined, 'Set the opening balance'),
            ('rename', Icons.edit_outlined, 'Rename'),
            ('up', Icons.arrow_upward, 'Move up'),
            ('archive', Icons.archive_outlined, 'Archive'),
          ])
            ListTile(
                leading: Icon(icon),
                title: Txt(label),
                onTap: () => Navigator.pop(c, id)),
        ]),
      ),
    );
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case 'check':
        await showReconcile(context, a);
      case 'opening':
        final v = await showForm(context, 'Opening balance', [
          Field('opening', 'Before the first transaction', FieldType.money,
              initial: a.i('opening'), min: -1e12),
        ]);
        if (v != null && context.mounted) {
          act(context, 'Opening balance set', () => store.patch('account', a.id, v));
        }
      case 'rename':
        final v = await showForm(context, 'Rename account',
            [Field('name', 'Name', FieldType.text, initial: tr(a.s('name')))]);
        if (v != null && context.mounted) {
          // An unchanged name stays translatable.
          if (v['name'] == tr(a.s('name'))) v['name'] = a.s('name');
          act(context, 'Renamed', () => store.patch('account', a.id, v));
        }
      case 'up':
        final list = store.accounts;
        final i = list.indexWhere((x) => x.id == a.id);
        if (i > 0) {
          final moved = list.removeAt(i);
          list.insert(i - 1, moved);
          store.run(() {
            for (var n = 0; n < list.length; n++) {
              if (list[n].i('order') != n) {
                store.patch('account', list[n].id, {'order': n});
              }
            }
          });
        }
      case 'archive':
        if (store.balance(a.id) != 0) {
          toast(context, 'Move the money out first. The balance must be 0.');
        } else {
          act(context, 'Archived',
              () => store.patch('account', a.id, {'archived': true}));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final month = store.monthTotals(now);
    final recent = store.transactions;
    final theme = Theme.of(context);
    final budget = store.setting<int>('budget');

    return ListView(padding: const EdgeInsets.all(16), children: [
      HeroCard(
        label: 'Total equity',
        value: shownMoney(store.totalEquity),
        note: tr('This month: {0} in, {1} out',
            [shownMoney(month.income), shownMoney(month.expense)]),
        action: HideButton(),
        children: [
          Row(children: [
            Expanded(
                child: HeroButton(
                    'Add', Icons.add, () => showTxSheet(context, 'income'))),
            const SizedBox(width: 6),
            Expanded(
                child: HeroButton('Spend', Icons.remove,
                    () => showTxSheet(context, 'expense'))),
            const SizedBox(width: 6),
            Expanded(
                child: HeroButton('Move', Icons.swap_horiz,
                    () => showTxSheet(context, 'transfer'))),
          ]),
        ],
      ),
      Panel(
        title: 'Accounts',
        action: TextButton.icon(
            onPressed: () => _addAccount(context),
            icon: const Icon(Icons.add),
            label: const Txt('Add')),
        children: [
          for (final a in store.accounts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Txt(a.s('name')),
              trailing: Txt(shownMoney(store.balance(a.id)),
                  style: theme.textTheme.titleMedium?.copyWith(
                      color: store.balance(a.id) < 0
                          ? theme.colorScheme.error
                          : null)),
              onTap: () => _account(context, a),
            ),
          for (final a in store.archivedAccounts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Txt(tr('{0} (archived)', [tr(a.s('name'))])),
              trailing: TextButton(
                  onPressed: () =>
                      store.patch('account', a.id, {'archived': false}),
                  child: const Txt('Use again')),
            ),
        ],
      ),
      if (budget > 0)
        Panel(children: [
          ProgressRow(
              label: 'Monthly budget',
              text: tr('{0} of {1}',
                  [shownMoney(month.expense), shownMoney(budget)]),
              value: month.expense / budget,
              color: month.expense > budget ? theme.colorScheme.error : null),
        ]),
      Panel(children: [
        for (final (icon, title, page) in <(IconData, String, Widget)>[
          (Icons.bar_chart, 'Reports', const ReportsPage()),
          (Icons.savings_outlined, 'Budget and goals', const PlansPage()),
          (Icons.handshake_outlined, 'Loans', const LoansPage()),
          (Icons.receipt_long_outlined, 'Bills', const BillsPage()),
        ])
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Txt(title),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(context, page)),
      ]),
      Panel(
        title: 'Recent',
        action: recent.length <= 8
            ? null
            : TextButton(
                onPressed: () => openPage(context, const TransactionsPage()),
                child: const Txt('See all')),
        children: [
          if (recent.isEmpty)
            const Txt('Nothing yet. Tap each account to set its opening '
                'balance, then add money and expenses as they happen.'),
          for (final t in recent.take(8)) TxTile(t),
        ],
      ),
    ]);
  }
}

class TxTile extends StatelessWidget {
  TxTile(this.t, {super.key});
  final Rec t;

  @override
  Widget build(BuildContext context) {
    final type = t.s('type');
    final transfer = type == 'transfer';
    final from = store.accountName(t.s('account'));
    final n = t.i('amount');
    final amount = switch (type) {
      'income' => '+${shownMoney(n)}',
      'expense' => '-${shownMoney(n)}',
      _ => shownMoney(n),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Txt(transfer
          ? tr('{0} to {1}', [from, store.accountName(t.s('to'))])
          : t.s('category')),
      subtitle: Txt([
        fmtDate(t.at('date')),
        if (!transfer) from,
        if (t.i('fee') > 0) tr('fee {0}', [shownMoney(t.i('fee'))]),
        if (t.s('note').isNotEmpty) t.s('note'),
      ].join(', ')),
      trailing: Txt(amount, style: Theme.of(context).textTheme.titleSmall),
      onTap: () async {
        final pick = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (type != 'fix')
                ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Txt('Edit'),
                    onTap: () => Navigator.pop(c, 'edit')),
              ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Txt('Move to bin'),
                  onTap: () => Navigator.pop(c, 'delete')),
            ]),
          ),
        );
        if (!context.mounted) return;
        if (pick == 'edit') await showTxSheet(context, type, edit: t);
        if (pick == 'delete' && context.mounted) {
          act(context, 'Moved to bin', () => store.remove(t));
        }
      },
    );
  }
}

class TransactionsPage extends StatelessWidget {
  const TransactionsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Txt('Transactions')),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final all = store.transactions;
            return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: all.length,
                itemBuilder: (_, i) => TxTile(all[i]));
          },
        ),
      );
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _mode = 1; // 0 week, 1 month, 2 year
  int _back = 0;

  /// Start and end of a period, [back] periods ago.
  (DateTime, DateTime, String) _period(int back) {
    final today = dateOnly(DateTime.now());
    if (_mode == 0) {
      final a = addDays(weekStart(today), -7 * back);
      return (a, addDays(a, 7), tr('Week of {0}',
          ['${digits(a.day)} ${tr(monthNames[a.month - 1])}']));
    }
    if (_mode == 1) {
      final a = DateTime(today.year, today.month - back);
      return (a, DateTime(a.year, a.month + 1), '${tr(monthNames[a.month - 1])} ${digits(a.year)}');
    }
    final y = today.year - back;
    return (DateTime(y), DateTime(y + 1), digits(y));
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Reports',
        build2: (context) {
          final (from, to, label) = _period(_back);
          final t = store.totals(from, to);
          final categories = t.byCategory.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          final past = [for (var i = 5; i >= 0; i--) _period(_back + i)];
          final spent = [for (final p in past) store.totals(p.$1, p.$2).expense];
          return [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Txt('Week')),
                ButtonSegment(value: 1, label: Txt('Month')),
                ButtonSegment(value: 2, label: Txt('Year')),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() {
                _mode = v.first;
                _back = 0;
              }),
            ),
            PeriodBar(
                label: label,
                back: () => setState(() => _back++),
                forward: _back == 0 ? null : () => setState(() => _back--)),
            Panel(title: 'Summary', children: [
              for (final (name, n) in [
                ('Income', t.income),
                ('Expense', -t.expense),
                if (t.fixes != 0) ('Corrections and loans', t.fixes),
                ('Money saved', t.net),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Txt(name)),
                    Txt(shownMoney(n),
                        style: Theme.of(context).textTheme.titleSmall),
                  ]),
                ),
            ]),
            Panel(title: 'Spending over time', children: [
              Bars(
                values: [for (final n in spent) n.toDouble()],
                labels: [
                  for (final p in past)
                    _mode == 0
                        ? digits('${p.$1.day}/${p.$1.month}')
                        : _mode == 1
                            ? monthNames[p.$1.month - 1]
                            : digits(p.$1.year)
                ],
                tips: [
                  for (var i = 0; i < past.length; i++)
                    '${past[i].$3}: ${shownMoney(spent[i])}'
                ],
              ),
            ]),
            Panel(title: 'By category', children: [
              if (categories.isEmpty) const Txt('No spending in this period.'),
              for (final e in categories)
                ProgressRow(
                    label: e.key,
                    text: '${shownMoney(e.value)} '
                        '(${digits((100 * e.value / t.expense).round())}%)',
                    value: e.value / t.expense),
            ]),
          ];
        },
      );
}

/// "<  label  >" with the forward arrow off when there is nothing ahead.
class PeriodBar extends StatelessWidget {
  const PeriodBar(
      {super.key, required this.label, required this.back, this.forward});
  final String label;
  final VoidCallback back;
  final VoidCallback? forward;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          IconButton(
              tooltip: tr('Earlier'),
              onPressed: back,
              icon: const Icon(Icons.chevron_left)),
          Expanded(
              child: Txt(label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium)),
          IconButton(
              tooltip: tr('Later'),
              onPressed: forward,
              icon: const Icon(Icons.chevron_right)),
        ]),
      );
}

class PlansPage extends StatelessWidget {
  const PlansPage({super.key});

  Future<void> _budget(BuildContext context) async {
    final limits = store.intMap('limits');
    final v = await showForm(context, 'Monthly budget', [
      Field('budget', 'Whole budget', FieldType.money,
          initial: store.setting<int>('budget'), optional: true),
      for (final c in expenseCategories)
        Field(c, tr('{0} limit', [tr(c)]), FieldType.money, initial: limits[c], optional: true),
    ]);
    if (v == null) return;
    store.patch('settings', 'app', {
      'budget': v['budget'],
      'limits': {
        for (final c in expenseCategories)
          if ((v[c] as int) > 0) c: v[c]
      },
    });
  }

  Future<void> _goal(BuildContext context, Rec? g) async {
    final v = await showForm(context, g == null ? 'New goal' : 'Edit goal', [
      Field('name', 'Name', FieldType.text,
          initial: g?.s('name'), hint: 'For example: Laptop'),
      Field('amount', 'Target', FieldType.money, initial: g?.i('amount'), min: 1),
      Field('account', 'Saved in', FieldType.choice,
          options: {'all': 'All accounts', ...accountOptions()},
          initial: g?.s('account')),
    ]);
    if (v != null && context.mounted) {
      act(context, 'Goal saved', () => store.put('goal', g?.id ?? newId(), v));
    }
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Budget and goals',
        add: () => _goal(context, null),
        build2: (context) {
          final t = store.monthTotals(DateTime.now());
          final budget = store.setting<int>('budget');
          final red = Theme.of(context).colorScheme.error;
          return [
            Panel(
              title: 'This month',
              action: TextButton(
                  onPressed: () => _budget(context), child: const Txt('Edit')),
              children: [
                if (budget == 0)
                  const Txt('No budget yet.')
                else
                  ProgressRow(
                      label: 'Whole budget',
                      text: tr('{0} of {1}',
                          [shownMoney(t.expense), shownMoney(budget)]),
                      value: t.expense / budget,
                      color: t.expense > budget ? red : null),
                for (final e in store.intMap('limits').entries)
                  ProgressRow(
                      label: e.key,
                      text: tr('{0} of {1}', [
                        shownMoney(t.byCategory[e.key] ?? 0),
                        shownMoney(e.value)
                      ]),
                      value: (t.byCategory[e.key] ?? 0) / e.value,
                      color: (t.byCategory[e.key] ?? 0) > e.value ? red : null),
              ],
            ),
            Panel(title: 'Savings goals', children: [
              if (store.all('goal').isEmpty) const Txt('Tap + to add a goal.'),
              for (final g in store.all('goal').toList())
                Row(children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _goal(context, g),
                      child: Builder(builder: (_) {
                        final have = g.s('account') == 'all'
                            ? store.totalEquity
                            : store.balance(g.s('account'));
                        return ProgressRow(
                            label: g.s('name'),
                            text: tr('{0} of {1}',
                                [shownMoney(have), shownMoney(g.i('amount'))]),
                            value: have / g.i('amount'));
                      }),
                    ),
                  ),
                  IconButton(
                      tooltip: tr('Move to bin'),
                      onPressed: () =>
                          act(context, 'Moved to bin', () => store.remove(g)),
                      icon: const Icon(Icons.delete_outline)),
                ]),
            ]),
          ];
        },
      );
}

class LoansPage extends StatelessWidget {
  const LoansPage({super.key});

  Future<void> _add(BuildContext context) async {
    final v = await showForm(context, 'New loan', [
      const Field('way', 'Type', FieldType.choice,
          options: {'lent': 'I lent money', 'owed': 'I borrowed money'}),
      const Field('person', 'Person', FieldType.text),
      const Field('amount', 'Amount', FieldType.money, min: 0.01),
      Field('account', 'Account to update', FieldType.choice,
          options: accountOptions(), optional: true),
      const Field('note', 'Note', FieldType.text, optional: true),
    ]);
    if (v == null || !context.mounted) return;
    act(context, 'Loan saved', () {
      store.put('loan', newId(), {
        'way': v['way'],
        'person': v['person'],
        'amount': v['amount'],
        'paid': 0,
        'note': v['note'],
      });
      _move(v['account'] as String, v['way'] == 'lent', v['amount'] as int,
          v['person'] as String);
    });
  }

  /// Moves loan money in or out of an account, when one was chosen.
  void _move(String account, bool out, int amount, String person) {
    if (account.isEmpty) return;
    store.saveTx(null,
        type: 'fix',
        account: account,
        amount: out ? -amount : amount,
        date: DateTime.now(),
        category: 'Loan',
        note: person);
  }

  Future<void> _pay(BuildContext context, Rec l) async {
    final left = l.i('amount') - l.i('paid');
    final v = await showForm(context, tr('Repayment, {0}', [l.s('person')]), [
      Field('amount', 'Amount', FieldType.money,
          initial: left, min: 0.01, max: left / 100),
      Field('account', 'Account to update', FieldType.choice,
          options: accountOptions(), optional: true),
    ]);
    if (v == null || !context.mounted) return;
    act(context, 'Repayment saved', () {
      store.patch('loan', l.id, {'paid': l.i('paid') + (v['amount'] as int)});
      _move(v['account'] as String, l.s('way') != 'lent', v['amount'] as int,
          l.s('person'));
    });
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Loans',
        add: () => _add(context),
        build2: (context) {
          final loans = store.all('loan').toList();
          int left(String way) => loans
              .where((l) => l.s('way') == way)
              .fold(0, (sum, l) => sum + l.i('amount') - l.i('paid'));
          return [
            Panel(title: 'Still open', children: [
              Txt(tr('Owed to you: {0}', [shownMoney(left('lent'))])),
              Txt(tr('You owe: {0}', [shownMoney(left('owed'))])),
              Txt('Not included in total equity.',
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
            for (final l in loans)
              Panel(
                title: l.s('person'),
                action: IconButton(
                    tooltip: tr('Move to bin'),
                    onPressed: () =>
                        act(context, 'Moved to bin', () => store.remove(l)),
                    icon: const Icon(Icons.delete_outline)),
                children: [
                  ProgressRow(
                      label: l.s('way') == 'lent' ? 'You lent' : 'You borrowed',
                      text: tr('{0} of {1} repaid', [
                        shownMoney(l.i('paid')),
                        shownMoney(l.i('amount'))
                      ]),
                      value: l.i('paid') / l.i('amount')),
                  if (l.s('note').isNotEmpty) Txt(l.s('note')),
                  if (l.i('paid') < l.i('amount'))
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                          onPressed: () => _pay(context, l),
                          child: const Txt('Add repayment')),
                    ),
                ],
              ),
          ];
        },
      );
}

class BillsPage extends StatelessWidget {
  const BillsPage({super.key});

  Future<void> _edit(BuildContext context, Rec? b) async {
    final v = await showForm(context, b == null ? 'New bill' : 'Edit bill', [
      Field('name', 'Name', FieldType.text,
          initial: b?.s('name'), hint: 'For example: Internet'),
      Field('amount', 'Usual amount', FieldType.money,
          initial: b?.i('amount'), min: 0.01),
      Field('day', 'Due day of the month', FieldType.number,
          initial: b?.i('day') ?? 1, min: 1, max: 31),
    ]);
    if (v == null || !context.mounted) return;
    act(
        context,
        'Bill saved',
        () => store.patch('bill', b?.id ?? newId(),
            {...v, 'day': (v['day'] as double).round()}));
  }

  Future<void> _pay(BuildContext context, Rec b) async {
    final v = await showForm(context, tr('Pay {0}', [b.s('name')]), [
      Field('amount', 'Amount', FieldType.money,
          initial: b.i('amount'), min: 0.01),
      Field('account', 'Pay from', FieldType.choice, options: accountOptions()),
    ]);
    if (v == null || !context.mounted) return;
    act(context, 'Bill paid',
        () => store.payBill(b, v['account'] as String, v['amount'] as int));
  }

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Bills',
        add: () => _edit(context, null),
        build2: (context) {
          final now = DateTime.now();
          final bills = store.all('bill').toList()
            ..sort((a, b) => a.i('day').compareTo(b.i('day')));
          return [
            if (bills.isEmpty)
              const Panel(children: [
                Txt('Tap + to add a monthly bill. You get a reminder 2 days '
                    'before it is due.')
              ]),
            for (final b in bills)
              Panel(
                title: b.s('name'),
                action: PopupMenuButton<String>(
                  onSelected: (p) => p == 'edit'
                      ? _edit(context, b)
                      : act(context, 'Moved to bin', () => store.remove(b)),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Txt('Edit')),
                    PopupMenuItem(value: 'delete', child: Txt('Move to bin')),
                  ],
                ),
                children: [
                  Row(children: [
                    Expanded(
                        child: Txt(tr('{0}, due {1}', [
                          shownMoney(b.i('amount')),
                          fmtDate(store.billDate(b, now))
                        ]))),
                    store.billPaid(b, now)
                        ? Txt('Paid', style: TextStyle(color: goodColor(context)))
                        : TextButton(
                            onPressed: () => _pay(context, b),
                            child: const Txt('Mark paid')),
                  ]),
                ],
              ),
          ];
        },
      );
}
