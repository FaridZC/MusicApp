import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/login_screen.dart';
import '../features/music/player/player_ui.dart';
import '../features/music/presentation/music_screens.dart';
import '../features/settings/settings_screen.dart';
import '../features/social/presentation/social_screens.dart';
import '../shared/app_shell.dart';
import 'config.dart';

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

const _socialTabs = [
  ShellDestination(Icons.home_outlined, Icons.home, 'Inicio'),
  ShellDestination(Icons.send_outlined, Icons.send, 'Mensajes'),
  ShellDestination(Icons.add_box_outlined, Icons.add_box, 'Crear'),
  ShellDestination(Icons.person_outline, Icons.person, 'Perfil'),
];

GoRoute _page(String path, Widget child) =>
    GoRoute(path: path, builder: (_, _) => child);

StatefulShellBranch _branch(String path, Widget child) =>
    StatefulShellBranch(routes: [_page(path, child)]);

final routerProvider = Provider<GoRouter>((ref) {
  final authRefresh = AppConfig.hasSupabase
      ? _StreamListenable(Supabase.instance.client.auth.onAuthStateChange)
      : null;
  ref.onDispose(() => authRefresh?.dispose());

  return GoRouter(
    initialLocation: '/musica',
    refreshListenable: authRefresh,
    redirect: (context, state) {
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
      ShellRoute(
        builder: (context, state, child) => PlayerHost(
          hasNavBar:
              state.uri.path.startsWith('/musica') ||
              state.uri.path.startsWith('/social'),
          child: child,
        ),
        routes: [
          _page('/ajustes', const SettingsScreen()),
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) =>
                AppShell(navigationShell: shell, destinations: _musicTabs),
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
              _branch('/musica/buscar', const SearchScreen()),
            ],
          ),
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) =>
                AppShell(navigationShell: shell, destinations: _socialTabs),
            branches: [
              _branch('/social', const SocialHomeScreen()),
              _branch('/social/mensajes', const MessagesScreen()),
              _branch('/social/crear', const CreatePostScreen()),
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
