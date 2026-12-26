/// The ledger. Balances are never stored: they are always added up from the
/// opening amounts and the transactions.
///
/// Transaction types: income, expense, transfer, and fix (a signed correction
/// or loan movement that is neither income nor spending).
library;

import 'store.dart';
import 'util.dart';
import 'lang.dart';

const incomeCategories = [
  'Salary', 'Business', 'Freelance', 'Gift', 'Interest', 'Other', //
];
const expenseCategories = [
  'Food', 'Transport', 'Bills', 'Rent', 'Shopping', 'Family', //
  'Health', 'Education', 'Recharge', 'Sadaqah', 'Other',
];

class MoneyTotals {
  int income = 0;
  int expense = 0; // includes transfer fees
  int fixes = 0;
  final byCategory = <String, int>{};
  int get net => income - expense + fixes;
}

extension Money on Store {
  List<Rec> get accounts => all('account').where((a) => !a.b('archived')).toList()
    ..sort((a, b) => a.i('order').compareTo(b.i('order')));

  List<Rec> get archivedAccounts =>
      all('account').where((a) => a.b('archived')).toList();

  String accountName(String id) => tr(find('account', id)?.s('name') ?? 'Unknown');

  Map<String, int> get balances =>
      cache.putIfAbsent('balances', _addUp) as Map<String, int>;

  Map<String, int> _addUp() {
    final sum = {for (final a in all('account')) a.id: a.i('opening')};
    void add(String id, int amount) => sum[id] = (sum[id] ?? 0) + amount;
    for (final t in all('tx')) {
      final n = t.i('amount');
      switch (t.s('type')) {
        case 'income' || 'fix':
          add(t.s('account'), n);
        case 'expense':
          add(t.s('account'), -n);
        case 'transfer':
          add(t.s('account'), -n - t.i('fee'));
          add(t.s('to'), n);
      }
    }
    return sum;
  }

  int balance(String id) => balances[id] ?? 0;

  /// Archived accounts must be empty, so adding all of them is correct.
  int get totalEquity => balances.values.fold(0, (a, b) => a + b);

  List<Rec> get transactions => all('tx').toList()
    ..sort((a, b) => b.at('date').compareTo(a.at('date')));

  /// Totals from [from] up to, but not including, [to].
  MoneyTotals totals(DateTime from, DateTime to) {
    final m = MoneyTotals();
    void spend(String category, int n) {
      m.expense += n;
      m.byCategory[category] = (m.byCategory[category] ?? 0) + n;
    }

    for (final t in all('tx')) {
      final d = t.at('date');
      if (d.isBefore(from) || !d.isBefore(to)) continue;
      switch (t.s('type')) {
        case 'income':
          m.income += t.i('amount');
        case 'expense':
          spend(t.s('category'), t.i('amount'));
        case 'transfer':
          if (t.i('fee') > 0) spend('Transfer fee', t.i('fee'));
        case 'fix':
          m.fixes += t.i('amount');
      }
    }
    return m;
  }

  MoneyTotals monthTotals(DateTime d) =>
      totals(DateTime(d.year, d.month), DateTime(d.year, d.month + 1));

  void saveTx(
    String? id, {
    required String type,
    required String account,
    required int amount,
    required DateTime date,
    String to = '',
    int fee = 0,
    String category = '',
    String note = '',
    String? reason,
  }) =>
      put(
          'tx',
          id ?? newId(),
          {
            'type': type,
            'account': account,
            'amount': amount,
            'date': date.toIso8601String(),
            if (type == 'transfer') 'to': to,
            if (type == 'transfer') 'fee': fee,
            'category': type == 'transfer' ? 'Transfer' : category,
            'note': note,
          },
          reason: reason);

  /// An entry that looks like the same one typed twice.
  Rec? similarTx(String type, String account, int amount, DateTime date,
      {String? except}) {
    for (final t in all('tx')) {
      if (t.id != except &&
          t.s('type') == type &&
          t.s('account') == account &&
          t.i('amount') == amount &&
          t.at('date').difference(date).inMinutes.abs() <= 30) {
        return t;
      }
    }
    return null;
  }

  /// Records a check of the real balance, and corrects any difference.
  void reconcile(String account, int actual, String reason) => run(() {
        final recorded = balance(account);
        put('recon', newId(), {
          'account': account,
          'recorded': recorded,
          'actual': actual,
          'reason': reason,
        });
        if (actual != recorded) {
          saveTx(null,
              type: 'fix',
              account: account,
              amount: actual - recorded,
              date: DateTime.now(),
              category: 'Correction',
              note: reason,
              reason: reason);
        }
      });

  DateTime? lastReconciled(String account) {
    DateTime? last;
    for (final r in all('recon')) {
      if (r.s('account') == account &&
          (last == null || r.created.isAfter(last))) {
        last = r.created;
      }
    }
    return last;
  }

  // ---------- bills ----------

  static String monthKey(DateTime d) => dayKey(d).substring(0, 7);

  /// The bill's day this month, or the last day of a shorter month.
  DateTime billDate(Rec bill, DateTime month) {
    final last = DateTime(month.year, month.month + 1, 0).day;
    final day = bill.i('day').clamp(1, last).toInt();
    return DateTime(month.year, month.month, day);
  }

  bool billPaid(Rec bill, DateTime month) {
    final paid = bill.v['paid'];
    return paid is List && paid.contains(monthKey(month));
  }

  void payBill(Rec bill, String account, int amount) => run(() {
        final now = DateTime.now();
        final paid = bill.v['paid'];
        patch('bill', bill.id, {
          'paid': [if (paid is List) ...paid, monthKey(now)],
        });
        saveTx(null,
            type: 'expense',
            account: account,
            amount: amount,
            date: now,
            category: 'Bills',
            note: bill.s('name'));
      });
}
