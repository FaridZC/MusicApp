import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config.dart';
import '../../../shared/app_shell.dart';
import '../data/music_providers.dart';
import '../data/music_source.dart';

String _greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Buenos días';
  if (h < 19) return 'Buenas tardes';
  return 'Buenas noches';
}

class MusicHomeScreen extends ConsumerWidget {
  const MusicHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_greeting()),
          ),
          const _SectionTitle('Top canciones'),
          _TrackList(provider: topTracksProvider, limit: 8),
        ],
      ),
    );
  }
}

class RankingsScreen extends ConsumerWidget {
  const RankingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rankings'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          _SectionTitle('Top ${AppConfig.defaultRegion}'),
          _TrackList(provider: topTracksProvider, numbered: true),
        ],
      ),
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Biblioteca'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: const ComingSoon(
        icon: Icons.library_music_outlined,
        text: 'Aquí estarán tus Favoritos y tus listas (paso 3).',
      ),
    );
  }
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Buscar'),
        actions: const [TopActions(inMusic: true)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 180),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Canciones o artistas',
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: (v) =>
                  ref.read(searchQueryProvider.notifier).set(v),
            ),
          ),
          if (query.isNotEmpty) _TrackList(provider: searchResultsProvider),
        ],
      ),
    );
  }
}

/// Mini reproductor provisional; el reproductor completo llega en el paso 3.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(nowPlayingProvider);
    if (track == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(28),
      ),
      child: ListTile(
        leading: _Artwork(track.artworkUrl, size: 44, circle: true),
        title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(track.artist, maxLines: 1),
        trailing: Icon(Icons.play_arrow_rounded, color: scheme.primary),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      );
}

class _TrackList extends ConsumerWidget {
  const _TrackList({
    required this.provider,
    this.limit,
    this.numbered = false,
  });

  final FutureProvider<List<Track>> provider;
  final int? limit;
  final bool numbered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppConfig.hasYoutube) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Falta la clave de YouTube (YOUTUBE_API_KEY). Mira el README.',
        ),
      );
    }
    return ref.watch(provider).when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Text('No se pudo cargar: $e'),
          ),
          data: (tracks) {
            final shown = limit == null ? tracks : tracks.take(limit!);
            var i = 0;
            return Column(
              children: [
                for (final t in shown)
                  ListTile(
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (numbered)
                          SizedBox(
                            width: 28,
                            child: Text('${++i}', textAlign: TextAlign.center),
                          ),
                        _Artwork(t.artworkUrl),
                      ],
                    ),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(t.artist, maxLines: 1),
                    onTap: () => ref.read(nowPlayingProvider.notifier).play(t),
                  ),
              ],
            );
          },
        );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork(this.url, {this.size = 52, this.circle = false});
  final String? url;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(circle ? size : 10);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: const Icon(Icons.music_note),
              )
            : Image.network(url!, fit: BoxFit.cover),
      ),
    );
  }
}
