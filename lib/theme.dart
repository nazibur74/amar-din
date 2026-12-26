/// Colours for light and dark mode, and a few branded widgets.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'developer.dart';
import 'native.dart';
import 'store.dart';
import 'util.dart';
import 'lang.dart';
import 'ui.dart';

const _seed = Color(0xFF4338CA);

ThemeData appTheme(Brightness b) {
  final base = ColorScheme.fromSeed(seedColor: _seed, brightness: b);
  final scheme = b == Brightness.light
      ? base.copyWith(
          primary: _seed,
          onPrimary: Colors.white,
          surface: const Color(0xFFF7F8FC),
          onSurface: const Color(0xFF111827),
          surfaceContainerLow: Colors.white,
          surfaceContainer: Colors.white,
        )
      : base.copyWith(
          primary: const Color(0xFFA5B4FC),
          onPrimary: const Color(0xFF1E1B4B),
          surface: const Color(0xFF0B1020),
          onSurface: const Color(0xFFE5E7EB),
          surfaceContainerLow: const Color(0xFF151B2E),
          surfaceContainer: const Color(0xFF111729),
        );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48))),
  );
}

Color goodColor(BuildContext c) => Theme.of(c).brightness == Brightness.light
    ? const Color(0xFF15803D)
    : const Color(0xFF86EFAC);

Color warnColor(BuildContext c) => Theme.of(c).brightness == Brightness.light
    ? const Color(0xFFB45309)
    : const Color(0xFFFCD34D);

/// An amount, or dots when the user hides amounts.
String shownMoney(int paisa) =>
    store.setting<bool>('hideAmounts') ? '৳ ••••••' : fmtMoney(paisa);

/// The large indigo card with the total.
class HeroCard extends StatelessWidget {
  const HeroCard(
      {super.key,
      required this.label,
      required this.value,
      required this.note,
      this.action,
      this.children = const []});
  final String label;
  final String value;
  final String note;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF4338CA), Color(0xFF6D28D9)],
          ),
        ),
        child: IconTheme.merge(
          data: const IconThemeData(color: Colors.white),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Txt(label)),
                  if (action != null) action!,
                ]),
                FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Txt(value,
                      style: const TextStyle(
                          fontSize: 34, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 4),
                Txt(note),
                if (children.isNotEmpty) const SizedBox(height: 16),
                ...children,
              ],
            ),
          ),
        ),
      );
}

/// A button for use on [HeroCard].
class HeroButton extends StatelessWidget {
  const HeroButton(this.label, this.icon, this.onPressed, {super.key});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF312E81),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Txt(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size / 4),
        child: Image.asset('assets/logo.png',
            width: size,
            height: size,
            fit: BoxFit.contain,
            semanticLabel: 'NEXORA'),
      );
}

/// "Developed by Nazibur Rahman", with a link on the name.
class DeveloperLine extends StatelessWidget {
  const DeveloperLine({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Txt('${tr('Developed by')} '),
          InkWell(
            onTap: () {
              Native.away = true; // the browser covers the app for a while
              Native.tryCall<bool>('openLink', {'url': developerLink});
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Txt(developerName,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      decoration: TextDecoration.underline,
                      fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      );
}

class Avatar extends StatelessWidget {
  Avatar({super.key, this.radius = 20});
  final double radius;

  @override
  Widget build(BuildContext context) {
    final photo = store.get('profile', 'me')?.s('photo') ?? '';
    final name = store.userName;
    return CircleAvatar(
      radius: radius,
      backgroundImage:
          photo.isEmpty ? null : MemoryImage(base64Decode(photo)),
      child: photo.isEmpty
          ? Txt(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(fontSize: radius * 0.9))
          : null,
    );
  }
}

/// A screen that rebuilds whenever a record changes.
class LivePage extends StatelessWidget {
  const LivePage(
      {super.key, required this.title, required this.build2, this.add, this.actions});
  final String title;
  final List<Widget> Function(BuildContext context) build2;
  final VoidCallback? add;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Txt(title), actions: actions),
        floatingActionButton: add == null
            ? null
            : FloatingActionButton(
                onPressed: add, tooltip: tr('Add'), child: const Icon(Icons.add)),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) => ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, add == null ? 24 : 96),
            children: build2(context),
          ),
        ),
      );
}

void openPage(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

/// Runs a change and offers to undo it.
void act(BuildContext context, String message, void Function() edit) {
  final messenger = ScaffoldMessenger.of(context);
  final change = store.run(edit);
  messenger.hideCurrentSnackBar();
  final bar = messenger.showSnackBar(SnackBar(
    content: Txt(message),
    duration: const Duration(seconds: 5),
    action:
        SnackBarAction(label: tr('Undo'), onPressed: () => store.undo(change)),
  ));
  // Newer Flutter versions keep a message with a button on screen forever.
  final timer = Timer(const Duration(seconds: 6), () {
    if (messenger.mounted) bar.close();
  });
  bar.closed.then((_) => timer.cancel());
}
