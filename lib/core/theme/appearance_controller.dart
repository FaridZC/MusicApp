import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Modo claro/oscuro, negro puro (OLED) y estilo (Clásico o Cristal),
/// elegidos en Ajustes.
class Appearance {
  const Appearance({
    this.mode = ThemeMode.system,
    this.pureBlack = false,
    this.glass = false,
    this.reduceTransparency = false,
  });
  final ThemeMode mode;
  final bool pureBlack;

  /// Estilo "Cristal" (tipo Liquid Glass). En false es el "Clásico".
  final bool glass;

  /// En Cristal, cambia el vidrio por un color sólido (sin desenfoque).
  final bool reduceTransparency;

  Appearance copyWith({
    ThemeMode? mode,
    bool? pureBlack,
    bool? glass,
    bool? reduceTransparency,
  }) => Appearance(
    mode: mode ?? this.mode,
    pureBlack: pureBlack ?? this.pureBlack,
    glass: glass ?? this.glass,
    reduceTransparency: reduceTransparency ?? this.reduceTransparency,
  );
}

class AppearanceController extends Notifier<Appearance> {
  static const _modeKey = 'theme_mode';
  static const _blackKey = 'pure_black';
  static const _glassKey = 'ui_glass';
  static const _reduceKey = 'reduce_transparency';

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
      glass: prefs.getBool(_glassKey) ?? false,
      reduceTransparency: prefs.getBool(_reduceKey) ?? false,
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    state = state.copyWith(mode: mode);
    await (await SharedPreferences.getInstance()).setString(
      _modeKey,
      mode.name,
    );
  }

  /// Aplica la apariencia guardada en tu cuenta (al entrar en otro celular).
  Future<void> apply(Appearance value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, value.mode.name);
    await prefs.setBool(_blackKey, value.pureBlack);
    await prefs.setBool(_glassKey, value.glass);
    await prefs.setBool(_reduceKey, value.reduceTransparency);
  }

  Future<void> setPureBlack(bool value) async {
    state = state.copyWith(pureBlack: value);
    await (await SharedPreferences.getInstance()).setBool(_blackKey, value);
  }

  Future<void> setGlass(bool value) async {
    state = state.copyWith(glass: value);
    await (await SharedPreferences.getInstance()).setBool(_glassKey, value);
  }

  Future<void> setReduceTransparency(bool value) async {
    state = state.copyWith(reduceTransparency: value);
    await (await SharedPreferences.getInstance()).setBool(_reduceKey, value);
  }
}

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(
  AppearanceController.new,
);
