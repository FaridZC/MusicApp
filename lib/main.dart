import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/account_sync.dart';
import 'core/app_icon.dart';
import 'core/config.dart';
import 'core/crash_report.dart';
import 'core/messenger.dart';
import 'core/push.dart';
import 'core/router.dart';
import 'core/tv.dart';
import 'core/updater.dart';
import 'core/theme/appearance_controller.dart';
import 'core/theme/theme_controller.dart';
import 'features/music/data/music_providers.dart';
import 'features/music/player/audio_engine.dart';
import 'features/music/player/player_controller.dart';
import 'features/social/data/now_playing.dart';
import 'features/social/data/social_providers.dart';
import 'features/settings/update_sheet.dart';
import 'shared/glass.dart';
import 'shared/tv_frame.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await detectTv();
  if (AppConfig.hasSupabase) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseKey,
    );
  }
  // En Android y iPhone la música sigue con la pantalla apagada (modo
  // personal): solo audio, con los controles del sistema.
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final background = mobile ? await BackgroundAudio.start() : null;
  runApp(
    ProviderScope(
      overrides: [backgroundAudioProvider.overrideWithValue(background)],
      child: const MusicApp(),
    ),
  );
}

class MusicApp extends ConsumerStatefulWidget {
  const MusicApp({super.key});

  @override
  ConsumerState<MusicApp> createState() => _MusicAppState();
}

class _MusicAppState extends ConsumerState<MusicApp> {
  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        ref.read(socialRepositoryProvider)?.touchLastSeen().ignore();
        // Android: el ícono elegido en Ajustes cambia al salir de la app,
        // solo si no suena música (algunos lanzadores cierran la app).
        if (!ref.read(playerProvider).isPlaying) {
          unawaited(AppIconController.applyPending());
        }
      },
    );
    // Si la app se cerró de golpe la vez anterior, muestra el motivo.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final router = ref.read(routerProvider);
      await showLastCrash(router);
      // Revisa si hay una versión nueva en GitHub (ventana flotante la
      // primera vez que aparece una).
      if (updatesSupported) unawaited(checkForUpdatesOnStart(ref, router));
    });
  }

  /// Al salir de la app (o pasarla a segundo plano) se anota la hora, así
  /// en el chat se ve "Activo hace X min" con la hora real.
  late final AppLifecycleListener _lifecycle;

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(accountSyncProvider)
      ..watch(nowPlayingSyncProvider)
      ..watch(pushSyncProvider);
    final look = ref.watch(appearanceProvider);
    final palette = look.neonOn
        ? ref.watch(neonPaletteProvider)
        : ref.watch(themeControllerProvider);
    final glass = GlassTheme(
      enabled: look.glass,
      // En la TV, siempre la versión liviana (sin desenfoques).
      reduceTransparency: look.reduceTransparency || isTv,
      neon: look.neonOn,
    );
    return MaterialApp.router(
      title: 'Veyra',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: appMessenger,
      theme: palette.toTheme(Brightness.light, glass: glass),
      darkTheme: palette.toTheme(
        Brightness.dark,
        pureBlack: look.pureBlack,
        glass: glass,
      ),
      themeMode: look.effectiveMode,
      // En Cristal, fondo degradado detrás de todas las pantallas.
      builder: (context, child) =>
          GlassBackdrop(child: isTv ? TvFrame(child: child!) : child!),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
