// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'config/app_config.dart';
import 'core/app_state.dart';
import 'core/sites/local_data.dart';
import 'design/theme.dart';
import 'l10n/app_localizations.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  final local = await LocalData.open();
  final state = AppState(config: config, local: local);
  await state.init();
  runApp(ExponentialApp(state: state));
}

class ExponentialApp extends StatefulWidget {
  const ExponentialApp({super.key, required this.state, this.router});
  final AppState state;
  final GoRouter? router;

  @override
  State<ExponentialApp> createState() => _ExponentialAppState();
}

class _ExponentialAppState extends State<ExponentialApp> {
  late final GoRouter _router = widget.router ?? buildRouter(widget.state);

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final s = widget.state;
          final supported = s.config.locales.map(Locale.new).where((l) => AppLocalizations.supportedLocales.contains(l)).toList();
          return MaterialApp.router(
            title: s.config.name,
            debugShowCheckedModeBanner: false,
            routerConfig: _router,
            theme: buildTheme(s.config, Brightness.light, highContrast: s.highContrast),
            darkTheme: buildTheme(s.config, Brightness.dark, highContrast: s.highContrast),
            highContrastTheme: buildTheme(s.config, Brightness.light, highContrast: true),
            highContrastDarkTheme: buildTheme(s.config, Brightness.dark, highContrast: true),
            themeMode: s.themeMode,
            locale: s.locale,
            supportedLocales: supported.isEmpty ? AppLocalizations.supportedLocales : supported,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) {
              // The in-app text size multiplies the system's (spec 12: up to 200 %).
              final mq = MediaQuery.of(context);
              final scaler = mq.textScaler.clamp(maxScaleFactor: 3.0);
              return MediaQuery(
                data: mq.copyWith(textScaler: _Mul(scaler, s.textScale)),
                child: child!,
              );
            },
          );
        },
      ),
    );
  }
}

class _Mul extends TextScaler {
  const _Mul(this.base, this.factor);
  final TextScaler base;
  final double factor;

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  // ignore: deprecated_member_use
  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) => other is _Mul && other.base == base && other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}
