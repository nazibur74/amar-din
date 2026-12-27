/// Opens every screen in light and dark mode and fails if one crashes.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amardin/backup_page.dart';
import 'package:amardin/calculator_page.dart';
import 'package:amardin/gate.dart';
import 'package:amardin/health_page.dart';
import 'package:amardin/history_page.dart';
import 'package:amardin/lang.dart';
import 'package:amardin/main.dart';
import 'package:amardin/money.dart';
import 'package:amardin/money_page.dart';
import 'package:amardin/namaz.dart';
import 'package:amardin/namaz_page.dart';
import 'package:amardin/profile_page.dart';
import 'package:amardin/session.dart';
import 'package:amardin/store.dart';
import 'package:amardin/system_health.dart';
import 'package:amardin/theme.dart';

void main() {
  void prepare(WidgetTester tester) {
    // Tall, so that everything on a scrolling page is built.
    tester.view.physicalSize = const Size(400, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('amardin/native'),
        (call) async => call.method == 'save' ? true : null);

    store.load([], 0);
    store.firstSetup('Test');
    final now = DateTime.now();
    store.saveTx(null,
        type: 'income', account: 'cash', amount: 500000, date: now, category: 'Salary');
    store.saveTx(null,
        type: 'expense', account: 'cash', amount: 12000, date: now, category: 'Food');
    store.put('loan', 'l',
        {'person': 'Karim', 'way': 'lent', 'amount': 5000, 'paid': 1000, 'note': ''});
    store.put('bill', 'b', {'name': 'Internet', 'amount': 50000, 'day': 12});
    store.put('goal', 'g', {'name': 'Laptop', 'amount': 9000000, 'account': 'all'});
    store.put('weight', '2027-01-01', {'kg': 70.5});
    store.put('sleep', 's', {
      'start': now.subtract(const Duration(hours: 9)).toIso8601String(),
      'end': now.subtract(const Duration(hours: 2)).toIso8601String(),
    });
    store.markPrayer(now, 'fajr', 'jamaat');
    store.remove(store.all('tx').first);
  }

  /// Runs a test. The test font is much wider than a real one, so text that
  /// does not fit is ignored. Every other error still fails the test.
  void screenTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        prepare(tester);
        final report = FlutterError.onError!;
        FlutterError.onError = (d) {
          if (!d.exceptionAsString().contains('overflowed')) report(d);
        };
        try {
          await body(tester);
        } finally {
          FlutterError.onError = report;
          lang = 'en';
        }
      });

  /// Ends timers and animations that belong to the screens.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  screenTest('the five tabs open', (tester) async {
    for (final theme in ['light', 'dark']) {
      session
        ..theme = theme
        ..stage = Stage.open;
      await tester.pumpWidget(const AmarDinApp());
      for (final tab in ['Money', 'Health', 'Namaz', 'Profile', 'Home']) {
        await tester.tap(find.descendant(
            of: find.byType(NavigationBar), matching: find.text(tab)));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Hello, Test'), findsOneWidget);
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text('Namaz')));
      await tester.pump(const Duration(seconds: 1));
      for (final tab in ['Insights', 'Fasting']) {
        await tester.tap(find.text(tab));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      await close(tester);
    }
  });

  screenTest('the language changes in Profile', (tester) async {
    session.stage = Stage.open;
    await tester.pumpWidget(const AmarDinApp());
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Profile')));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('বাংলা'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('প্রোফাইল'), findsWidgets);
    expect(find.text('সেটিংস'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Settings'), findsOneWidget);
    await close(tester);
  });

  final pages = <String, Widget Function()>{
    'reports': () => const ReportsPage(),
    'transactions': () => const TransactionsPage(),
    'plans': () => const PlansPage(),
    'loans': () => const LoansPage(),
    'bills': () => const BillsPage(),
    'sleep': () => const SleepPage(),
    'weight': () => const WeightPage(),
    'prayer settings': () => const PrayerSettingsPage(),
    'security': () => const SecurityPage(),
    'reminders': () => const RemindersPage(),
    'alerts': () => const AlertsPage(),
    'export': () => const ExportPage(),
    'about': () => const AboutPage(),
    'backup': () => const BackupPage(),
    'system health': () => const SystemHealthPage(),
    'repair': () => const RepairPage(),
    'diagnostics': () => const DiagnosticsPage(),
    'search': () => const SearchPage(),
    'history': () => const AuditPage(),
    'bin': () => const BinPage(),
    'calculator': () => const CalculatorPage(),
    'login': () => const LoginPage(),
    'recover': () => const RecoverPage(),
    'setup': () => const SetupPage(),
    'damaged': () => const DamagedPage(),
  };
  pages.forEach((name, page) {
    screenTest('$name opens', (tester) async {
      for (final b in Brightness.values) {
        lang = b == Brightness.dark ? 'bn' : 'en'; // both languages
        await tester.pumpWidget(MaterialApp(theme: appTheme(b), home: page()));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(Scaffold), findsWidgets);
        await close(tester);
      }
    });
  });

  screenTest('a new account needs a name and matching passwords',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light), home: const WelcomePage()));
    Future<void> submit() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pump();
    }

    await submit();
    expect(find.text('Enter your name.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'Rahim');
    await tester.enterText(find.byType(TextField).at(1), 'short');
    await submit();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'long enough');
    await tester.enterText(find.byType(TextField).at(2), 'different one');
    await submit();
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
    await close(tester);
  });

  screenTest('an expense can be added from the form', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => showTxSheet(context, 'expense'),
                child: const Text('open')),
          ),
        )));
    final before = store.balance('bkash');
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, '250');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(store.balance('bkash'), before - 25000);
    await close(tester);
  });
}
