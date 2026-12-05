import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps the display on while the app is reading aloud.
///  * Android: FLAG_KEEP_SCREEN_ON on the activity window (MainActivity.kt).
///  * Windows: SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED).
/// The phone's own screen-timeout setting applies again as soon as reading
/// stops or pauses.
class ScreenAwake {
  static const _ch = MethodChannel('smart_voice_reader/screen');
  static bool _on = false;

  static Future<void> set(bool on) async {
    if (on == _on) return;
    _on = on;
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('keepOn', {'on': on});
      } else if (Platform.isWindows) {
        _windows(on);
      }
    } catch (_) {
      // Not critical: the screen simply follows the system timeout.
    }
  }

  static int Function(int)? _setState;

  static void _windows(bool on) {
    _setState ??= DynamicLibrary.open('kernel32.dll')
        .lookupFunction<Uint32 Function(Uint32), int Function(int)>('SetThreadExecutionState');
    const esContinuous = 0x80000000;
    const esSystemRequired = 0x00000001;
    const esDisplayRequired = 0x00000002;
    _setState!(on ? (esContinuous | esSystemRequired | esDisplayRequired) : esContinuous);
  }
}
