import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/login_screen.dart';
import '../features/music/player/player_ui.dart';
import '../features/music/presentation/music_screens.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/storage_screen.dart';
import '../features/social/data/social_models.dart';
import '../features/social/presentation/activity_screen.dart';
import '../features/social/presentation/create_screen.dart';
import '../features/social/presentation/messages_screens.dart';
import '../features/social/presentation/profile_screens.dart';
import '../features/social/presentation/social_screens.dart';
import '../features/music/data/music_source.dart';
import '../features/music/presentation/album_screens.dart';
import '../features/social/presentation/social_widgets.dart';
import '../features/social/presentation/story_viewer.dart';
import '../shared/app_shell.dart';
import 'config.dart';
import 'tv.dart';

const _musicTabs = [
  ShellDestination(Icons.home_outlined, Icons.home, 'Inicio'),
  ShellDestination(Icons.bar_chart_outlined, Icons.bar_chart, 'Rankings'),
  ShellDestination(
    Icons.library_music_outlined,
    Icons.library_music,
    'Biblioteca',
  ),
  ShellDestination(Icons.search, Icons.search, 'Buscar'),
];

Widget _unread(Widget icon) => UnreadBadge(child: icon);

const _socialTabs = [
  ShellDestination(Icons.home_outlined, Icons.home, 'Inicio'),
  ShellDestination(
    Icons.send_outlined,
    Icons.send,
    'Mensajes',
    wrapIcon: _unread,
  ),
  ShellDestination(
    Icons.add_box_outlined,
    Icons.add_box,
    'Crear',
    opens: '/crear',
  ),
  ShellDestination(Icons.person_outline, Icons.person, 'Perfil'),
];

GoRoute _page(String path, Widget child) =>
    GoRoute(path: path, builder: (_, _) => child);

StatefulShellBranch _branch(String path, Widget child) =>
    StatefulShellBranch(routes: [_page(path, child)]);

/// Pantallas que muestran la barra inferior (el mini reproductor va encima).
bool _hasNavBar(String path) =>
    path == '/musica' ||
    path.startsWith('/musica/') ||
    const {'/social', '/social/mensajes', '/social/perfil'}.contains(path);

/// Pantallas donde el minirreproductor taparía lo de abajo (la caja para
/// escribir de un chat): ahí se esconde, pero la música sigue sonando.
bool hidesMiniPlayer(String path) =>
    RegExp(r'^/social/mensajes/[^/]+').hasMatch(path);

final routerProvider = Provider<GoRouter>((ref) {
  final authRefresh = AppConfig.hasSupabase
      ? _StreamListenable(Supabase.instance.client.auth.onAuthStateChange)
      : null;
  ref.onDispose(() => authRefresh?.dispose());

  return GoRouter(
    initialLocation: '/musica',
    refreshListenable: authRefresh,
    redirect: (context, state) {
      // En la TV solo hay música.
      if (isTv &&
          RegExp(r'^/(social|crear|historias)').hasMatch(state.uri.path)) {
        return '/musica';
      }
      // Sin Supabase configurado se puede probar la app sin cuenta.
      if (!AppConfig.hasSupabase) {
        return state.matchedLocation == '/login' ? '/musica' : null;
      }
      final loggedIn = Supabase.instance.client.auth.currentSession != null;
      final atLogin = state.matchedLocation == '/login';
      if (!loggedIn) return atLogin ? null : '/login';
      if (atLogin) return '/musica';
      return null;
    },
    routes: [
      _page('/login', const LoginScreen()),
      // Editor de historias y publicaciones: pantalla completa, sin la
      // barra inferior ni el mini reproductor (la música sigue sonando).
      GoRoute(
        path: '/crear',
        pageBuilder: (_, state) => CustomTransitionPage(
          key: state.pageKey,
          fullscreenDialog: true,
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          transitionsBuilder: (_, animation, _, child) => SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          ),
          child: CreatePostScreen(
            startWithStory: state.uri.queryParameters['tipo'] == 'historia',
            initialImage: state.extra is PickedImage
                ? state.extra as PickedImage
                : null,
          ),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) => PlayerHost(
          hasNavBar: _hasNavBar(state.uri.path),
          // En la TV taparía lo seleccionado en Ajustes.
          hideMini:
              hidesMiniPlayer(state.uri.path) ||
              (isTv && !_hasNavBar(state.uri.path)),
          child: child,
        ),
        routes: [
          _page('/ajustes', const SettingsScreen()),
          _page('/ajustes/almacenamiento', const StorageScreen()),
          _page('/social/buscar', const PeopleSearchScreen()),
          _page('/social/actividad', const ActivityScreen()),
          _page('/social/perfil/editar', const EditProfileScreen()),
          GoRoute(
            path: '/social/u/:id',
            builder: (_, state) =>
                UserProfileScreen(userId: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'red',
                builder: (_, state) => FollowListScreen(
                  userId: state.pathParameters['id']!,
                  initialTab:
                      int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0,
                  profile: state.extra as Profile?,
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/social/p/:id',
            builder: (_, state) =>
                PostScreen(postId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/social/lista/:id',
            builder: (_, state) => SharedPlaylistScreen(
              id: state.pathParameters['id']!,
              name: state.uri.queryParameters['nombre'] ?? '',
            ),
          ),
          GoRoute(
            path: '/social/mensajes/:id',
            builder: (_, state) => ChatScreen(
              conversationId: state.pathParameters['id']!,
              other: state.extra as Profile?,
            ),
          ),
          GoRoute(
            path: '/historias/:index',
            builder: (_, state) => StoryViewerScreen(
              groupIndex: int.tryParse(state.pathParameters['index']!) ?? 0,
            ),
          ),
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => AppShell(
              navigationShell: shell,
              destinations: _musicTabs,
              sidebarExtra: const SidebarPlaylists(),
            ),
            branches: [
              _branch('/musica', const MusicHomeScreen()),
              _branch('/musica/rankings', const RankingsScreen()),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/musica/biblioteca',
                    builder: (_, _) => const LibraryScreen(),
                    routes: [
                      GoRoute(
                        path: 'lista/:id',
                        builder: (_, state) =>
                            PlaylistScreen(id: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/musica/buscar',
                    builder: (_, _) => const SearchScreen(),
                    routes: [
                      GoRoute(
                        path: 'artista/:id',
                        builder: (_, state) => ArtistScreen(
                          id: state.pathParameters['id']!,
                          name: state.uri.queryParameters['nombre'] ?? '',
                          imageUrl: state.uri.queryParameters['foto'],
                        ),
                      ),
                      GoRoute(
                        path: 'album/:id',
                        builder: (_, state) => AlbumScreen(
                          album: Album(
                            id: state.pathParameters['id']!,
                            title: state.uri.queryParameters['titulo'] ?? '',
                            artist: state.uri.queryParameters['artista'] ?? '',
                            artworkUrl: state.uri.queryParameters['foto'],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => AppShell(
              navigationShell: shell,
              destinations: _socialTabs,
              inMusic: false,
            ),
            branches: [
              _branch('/social', const SocialHomeScreen()),
              _branch('/social/mensajes', const MessagesScreen()),
              _branch('/social/perfil', const ProfileScreen()),
            ],
          ),
        ],
      ),
    ],
  );
});

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<dynamic> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }
  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
