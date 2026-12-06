import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_themes.dart';

/// Guarda y recuerda el tema de color elegido en Ajustes.
class ThemeController extends Notifier<AppPalette> {
  static const _key = 'palette_id';

  @override
  AppPalette build() {
    _load();
    return appPalettes.first;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = paletteById(prefs.getString(_key));
  }

  Future<void> select(AppPalette palette) async {
    state = palette;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, palette.id);
  }
}

final themeControllerProvider = NotifierProvider<ThemeController, AppPalette>(
  ThemeController.new,
);
