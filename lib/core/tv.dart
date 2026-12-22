import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ¿La app corre en una TV (Android TV / Google TV)? Se averigua una vez al
/// abrir ([detectTv]). En la TV solo hay música: sin Social, sin descargas,
/// sin karaoke, y todo se maneja con el control remoto.
bool get isTv => _isTv;
bool _isTv = false;
const _key = 'is_tv';

@visibleForTesting
set debugIsTv(bool value) => _isTv = value;

Future<void> detectTv() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final prefs = await SharedPreferences.getInstance();
  try {
    _isTv =
        await const MethodChannel('musicapp/app').invokeMethod<bool>('isTv') ??
        false;
    if (_isTv) await prefs.setBool(_key, true);
  } catch (_) {
    // El servicio de música puede abrir la app sin su pantalla (un botón de
    // reproducir): ahí no hay a quién preguntar y vale lo ya averiguado.
    _isTv = prefs.getBool(_key) ?? false;
  }
  // En la TV no hay pantalla táctil: la selección siempre se ve.
  if (_isTv) {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  }
}
