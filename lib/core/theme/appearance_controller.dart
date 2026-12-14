import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Modo claro/oscuro y negro puro (OLED), elegidos en Ajustes.
class Appearance {
  const Appearance({this.mode = ThemeMode.system, this.pureBlack = false});
  final ThemeMode mode;
  final bool pureBlack;
}

class AppearanceController extends Notifier<Appearance> {
  static const _modeKey = 'theme_mode';
  static const _blackKey = 'pure_black';

  @override
  Appearance build() {
    _load();
    return const Appearance();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = Appearance(
      mode: ThemeMode.values.firstWhere(
        (m) => m.name == prefs.getString(_modeKey),
        orElse: () => ThemeMode.system,
      ),
      pureBlack: prefs.getBool(_blackKey) ?? false,
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    state = Appearance(mode: mode, pureBlack: state.pureBlack);
    await (await SharedPreferences.getInstance()).setString(
      _modeKey,
      mode.name,
    );
  }

  /// Aplica la apariencia guardada en tu cuenta (al entrar en otro celular).
  Future<void> apply(Appearance value) async {
    await setMode(value.mode);
    await setPureBlack(value.pureBlack);
  }

  Future<void> setPureBlack(bool value) async {
    state = Appearance(mode: state.mode, pureBlack: value);
    await (await SharedPreferences.getInstance()).setBool(_blackKey, value);
  }
}

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(
  AppearanceController.new,
);
