import 'package:flutter/foundation.dart' show Uint8List;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/messenger.dart';
import '../../../shared/app_sheet.dart';
import '../../social/data/social_providers.dart';
import '../data/artwork.dart';
import '../data/music_source.dart';
import '../presentation/music_widgets.dart';
import 'player_ui.dart';

/// Máximo de líneas en la tarjeta para compartir.
const maxShareLines = 5;

/// Ventana para compartir una tarjeta con [lines] de la letra: dentro de la
/// app (como historia) o en otra app (Instagram, WhatsApp…).
Future<void> showShareLyrics(
  BuildContext context, {
  required Track track,
  required List<String> lines,
}) => showAppSheet<void>(
  context: context,
  height: 0.9,
  builder: (_) => _ShareLyricsSheet(track: track, lines: lines),
);

class _ShareLyricsSheet extends ConsumerStatefulWidget {
  const _ShareLyricsSheet({required this.track, required this.lines});
  final Track track;
  final List<String> lines;

  @override
  ConsumerState<_ShareLyricsSheet> createState() => _ShareLyricsSheetState();
}

class _ShareLyricsSheetState extends ConsumerState<_ShareLyricsSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  /// La tarjeta como imagen PNG de 1080 px de ancho (formato historia 9:16).
  Future<Uint8List?> _render() async {
    final boundary =
        _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(
      pixelRatio: 1080 / boundary.size.width,
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _inApp() async {
    setState(() => _busy = true);
    final bytes = await _render();
    if (!mounted) return;
    setState(() => _busy = false);
    if (bytes == null) return;
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push('/crear?tipo=historia', extra: (bytes: bytes, ext: 'png'));
  }

  Future<void> _external() async {
    setState(() => _busy = true);
    try {
      final bytes = await _render();
      if (bytes == null) return;
      final t = widget.track;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, mimeType: 'image/png', name: 'letra.png'),
          ],
          fileNameOverrides: ['letra.png'],
          text: '"${t.title}" de ${t.artist}',
        ),
      );
    } catch (_) {
      showAppMessage('No se pudo compartir. Intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialRepositoryProvider) != null;
    final height = MediaQuery.sizeOf(context).height;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SheetHeader(title: 'Compartir letra', icon: Icons.ios_share),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SizedBox(
            height: height * 0.42,
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: RepaintBoundary(
                  key: _card,
                  child: LyricsCard(track: widget.track, lines: widget.lines),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          )
        else ...[
          if (social)
            SheetAction(
              icon: Icons.auto_awesome_outlined,
              label: 'Dentro de la app',
              subtitle: 'Como historia',
              highlighted: true,
              onTap: _inApp,
            ),
          SheetAction(
            icon: Icons.ios_share,
            label: 'Aplicación externa',
            subtitle: 'Instagram, WhatsApp y más',
            index: 1,
            onTap: _external,
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Tarjeta para compartir: fondo con el color de la portada, la portada,
/// las líneas elegidas en grande, y la canción y el artista abajo.
class LyricsCard extends ConsumerWidget {
  const LyricsCard({super.key, required this.track, required this.lines});
  final Track track;
  final List<String> lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(trackArtworkProvider(track));
    final tint =
        (url == null ? null : ref.watch(artColorProvider(url)).value) ??
        Theme.of(context).colorScheme.primary;
    final deep = Color.lerp(tint, Colors.black, 0.65)!;
    return LayoutBuilder(
      builder: (context, box) {
        // Todo se mide según el ancho, así la imagen se ve igual en cualquier
        // tamaño.
        final u = box.maxWidth / 100;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4 * u),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(tint, Colors.black, 0.25)!, deep],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(8 * u),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                Row(
                  children: [
                    Artwork(url, size: 16 * u, radius: 2.5 * u),
                    SizedBox(width: 4 * u),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 5 * u,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 4 * u,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 7 * u),
                for (final line in lines)
                  Padding(
                    padding: EdgeInsets.only(bottom: 2.5 * u),
                    child: Text(
                      line,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 7.2 * u,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ),
                const Spacer(),
                Row(
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      color: Colors.white70,
                      size: 4.5 * u,
                    ),
                    SizedBox(width: 1.5 * u),
                    Text(
                      'Music App',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 3.6 * u,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
