import 'package:flutter/widgets.dart';

import 'controllers/export_service.dart';
import 'controllers/reader_controller.dart';
import 'core/document_loader.dart';
import 'core/ocr/ocr_service.dart';
import 'core/settings.dart';
import 'core/tts/engine_hub.dart';

/// Long-lived objects shared by all screens.
class AppServices {
  AppServices(this.settings)
      : hub = EngineHub(settings),
        ocr = OcrService(settings) {
    reader = ReaderController(hub, settings);
    loader = DocumentLoader(ocr);
    exporter = ExportService(hub, settings);
  }

  final AppSettings settings;
  final EngineHub hub;
  final OcrService ocr;
  late final ReaderController reader;
  late final DocumentLoader loader;
  late final ExportService exporter;
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope missing');
    return s!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}
