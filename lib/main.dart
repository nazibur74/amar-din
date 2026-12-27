import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'gate.dart';
import 'health_page.dart';
import 'home_page.dart';
import 'money_page.dart';
import 'namaz_page.dart';
import 'profile_page.dart';
import 'session.dart';
import 'store.dart';
import 'system_health.dart';
import 'theme.dart';
import 'lang.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  session.start();
  runApp(const AmarDinApp());
}

class AmarDinApp extends StatelessWidget {
  const AmarDinApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) => Listener(
          onPointerDown: (_) => session.touched(),
          child: MaterialApp(
            // A new key closes every open screen when the app locks, and
            // draws everything again in the new language.
            key: ValueKey((session.stage, lang)),
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('bn')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            title: 'Amar Din',
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            darkTheme: appTheme(Brightness.dark),
            themeMode: session.themeMode,
            home: switch (session.stage) {
              Stage.loading => const Scaffold(body: Center(child: Logo())),
              Stage.welcome => const WelcomePage(),
              Stage.setup => const SetupPage(),
              Stage.locked => const LoginPage(),
              Stage.damaged => const DamagedPage(),
              Stage.open => const Shell(),
            },
          ),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static int _tab = 0; // static, so a language change stays on the same tab
  late final Timer _checks;

  @override
  void initState() {
    super.initState();
    runChecks();
    _checks = Timer.periodic(const Duration(minutes: 5), (_) => runChecks());
  }

  @override
  void dispose() {
    _checks.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store, systemChecks]),
        builder: (context, _) => Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              if (store.saveFailed)
                const MaterialBanner(
                  content: Txt('The last change could not be saved. Check '
                      'your free storage, then close and reopen the app.'),
                  leading: Icon(Icons.error_outline),
                  actions: [SizedBox.shrink()],
                ),
              Expanded(
                // Not const: these must rebuild when a record changes.
                child: switch (_tab) {
                  0 => HomePage(openTab: (i) => setState(() => _tab = i)),
                  1 => MoneyPage(),
                  2 => HealthPage(),
                  3 => NamazPage(),
                  _ => ProfilePage(),
                },
              ),
            ]),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: tr('Home')),
              NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  selectedIcon: Icon(Icons.account_balance_wallet),
                  label: tr('Money')),
              NavigationDestination(
                  icon: Icon(Icons.favorite_outline),
                  selectedIcon: Icon(Icons.favorite),
                  label: tr('Health')),
              NavigationDestination(
                  icon: Icon(Icons.mosque_outlined),
                  selectedIcon: Icon(Icons.mosque),
                  label: tr('Namaz')),
              NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: tr('Profile')),
            ],
          ),
        ),
      );
}
