import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../music/data/music_source.dart';
import '../../music/player/player_controller.dart';
import 'social_providers.dart';

/// Lo que escucha una persona ahora mismo (null = nada).
final nowPlayingProvider = FutureProvider.autoDispose.family<Track?, String>(
  (ref, userId) =>
      ref.watch(socialRepositoryProvider)?.nowPlaying(userId) ?? Future.value(),
);

/// Ajustes > Cuenta > "Mostrar lo que escucho" (encendido por defecto).
class ShareNowPlaying extends Notifier<bool> {
  static const _key = 'share_now_playing';

  @override
  bool build() {
    SharedPreferences.getInstance().then((p) {
      final saved = p.getBool(_key);
      if (saved != null && saved != state) state = saved;
    });
    return true;
  }

  Future<void> set(bool value) async {
    state = value;
    await (await SharedPreferences.getInstance()).setBool(_key, value);
  }
}

final shareNowPlayingProvider = NotifierProvider<ShareNowPlaying, bool>(
  ShareNowPlaying.new,
);

/// Avisa a tu perfil qué canción suena (o que ya no suena nada). Espera unos
/// segundos para no escribir en cada pausa breve o carga. Lo vigila el
/// widget raíz; no hace nada sin cuenta.
final nowPlayingSyncProvider = Provider<void>((ref) {
  final repo = ref.watch(socialRepositoryProvider);
  if (repo == null) return;

  Timer? later;
  Track? sent;
  var first = true;

  void sync() {
    later?.cancel();
    later = Timer(const Duration(seconds: 3), () {
      final s = ref.read(playerProvider);
      final share = ref.read(shareNowPlayingProvider);
      final track = share && s.isPlaying ? s.current : null;
      if (!first && track == sent) return;
      first = false;
      sent = track;
      repo.setNowPlaying(track).ignore();
    });
  }

  ref
    ..onDispose(() => later?.cancel())
    ..listen(
      playerProvider.select((s) => (s.current, s.isPlaying)),
      (_, _) => sync(),
    )
    ..listen(shareNowPlayingProvider, (_, _) => sync());
});
