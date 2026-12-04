import 'package:flutter/material.dart';

import 'app_services.dart';
import 'core/settings.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();
  final services = AppServices(settings);
  runApp(SmartVoiceReaderApp(services: services));
}

class SmartVoiceReaderApp extends StatelessWidget {
  const SmartVoiceReaderApp({super.key, required this.services});

  final AppServices services;

  static const fontFallback = <String>[
    'NotoSansBengali',
    'NotoNaskhArabic',
    'Nirmala UI', // Windows Bangla
    'Segoe UI',
    'Roboto',
  ];

  ThemeData _theme(Brightness b) {
    final base = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00796B), brightness: b),
      useMaterial3: true,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamilyFallback: fontFallback),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      child: ListenableBuilder(
        listenable: services.settings,
        builder: (context, _) => MaterialApp(
          title: 'Smart voice reader by Dr. Reza',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: services.settings.themeMode,
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
