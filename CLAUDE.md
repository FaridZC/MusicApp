# MusicApp: guía para Claude

App de música + red social estilo Instagram. **Flutter** (web, Android, escritorio),
estado con **Riverpod**, rutas con **go_router**, backend **Supabase**, música desde
**YouTube** (Data API v3 + `youtube_player_iframe`). UI y textos en español.

## Cómo trabajar en este repo (ahorro de tokens)

- **Usa el mapa de abajo para ir directo al archivo.** Para un cambio pequeño, abre
  solo los archivos implicados; no explores todo `lib/` ni leas archivos "por si acaso".
- Si un archivo es grande (>300 líneas), busca primero con grep la clase o función
  y lee solo ese rango.
- **No leas** las carpetas de plataforma (`android/`, `ios/`, `macos/`, `linux/`,
  `windows/`, `web/`), `pubspec.lock`, `build/` ni `.dart_tool/`, salvo que la tarea
  sea de esa plataforma (permisos, iconos, compilación).
- Si añades, mueves o renombras archivos o clases importantes, **actualiza este mapa**.

## Mapa de `lib/` (líneas aprox.)

### Núcleo
| Archivo | Contenido |
|---|---|
| `main.dart` (37) | `main()`: init Supabase; widget raíz `MusicApp` (aplica tema) |
| `core/config.dart` (17) | `AppConfig`: claves por `--dart-define` (`hasSupabase`, `hasYoutube`, `defaultRegion`) |
| `core/messenger.dart` (12) | `appMessenger`, `showAppMessage()`: avisos (SnackBar) desde cualquier parte |
| `core/router.dart` (180) | `routerProvider` (GoRouter): todas las rutas, redirección a login, barra inferior |
| `core/theme/app_themes.dart` (150) | `AppPalette`, lista de paletas de color, `paletteById()` |
| `core/theme/theme_controller.dart` (30) | `themeControllerProvider`: paleta elegida (guardada) |
| `core/theme/appearance_controller.dart` (49) | `appearanceProvider`: Sistema/Claro/Oscuro + negro puro OLED |
| `shared/app_shell.dart` (116) | `AppShell` (barra inferior), `TopActions`, `ComingSoon` |

### Auth
| Archivo | Contenido |
|---|---|
| `features/auth/auth_providers.dart` (16) | `supabaseProvider`, `authStateProvider`, `currentUserProvider` |
| `features/auth/login_screen.dart` (160) | `LoginScreen`: registro e inicio de sesión con correo |

### Música: datos
| Archivo | Contenido |
|---|---|
| `features/music/data/music_source.dart` (98) | Modelo `Track`, `MusicSourceCapabilities`, contrato abstracto `MusicSource`, `Artist`, `ArtistCatalog` |
| `features/music/data/youtube_music_source.dart` (172) | `YoutubeMusicSource` (API oficial, solo web y rankings), `cleanTitle`, `cleanArtist`, `parseIsoDuration`, `MusicSourceException` |
| `features/music/data/youtube_direct_source.dart` (290) | `YoutubeDirectSource`: "modo personal" sin API ni cuota (búsqueda con `youtube_explode_dart`), artistas, `audioLinks()` (NewPipe primero, luego reservas) |
| `features/music/data/newpipe_streams.dart` (75) | `MediaLink`, `StreamSet`, `NewPipeStreams`: canal `musicapp/newpipe` hacia NewPipe Extractor (Android) |
| `features/music/data/library_repository.dart` (373) | `Playlist`, `LibraryRepository` → `SupabaseLibraryRepository` (l. 58) y `LocalLibraryRepository` (l. 239, sin cuenta); favoritos, listas, historial |
| `features/music/data/music_providers.dart` (170) | Providers: `backgroundAudioProvider`, `musicSourceProvider` (**aquí se cambia la fuente**: directa en móvil, API en web), `topTracksProvider`, `searchQuery/ResultsProvider`, `artistResultsProvider`, `artistTracksProvider`, `libraryRepositoryProvider`, `playbackEngineProvider`, favoritos/listas/recientes, `LibraryActions` |

### Música: reproductor
| Archivo | Contenido |
|---|---|
| `features/music/player/playback_engine.dart` (55) | Contrato `PlaybackEngine`, `EngineStatus`, `RemoteControls`, `MediaMode`, `MediaModeSwitch` |
| `features/music/player/audio_engine.dart` (260) | `BackgroundAudio` (audio_service: segundo plano y notificación), `AudioEngine` (just_audio, solo audio) |
| `features/music/player/hybrid_engine.dart` (210) | `HybridEngine`: alterna Audio/Video (audio = `AudioEngine`, video = `YoutubeEngine`), pasa solo al otro modo si uno falla |
| `features/music/player/youtube_engine.dart` (125) | `YoutubeEngine` (IFrame, web); `UnsupportedEngine` (Windows/Linux) |
| `features/music/player/player_controller.dart` (303) | `PlaybackState`, `LoopMode`, `PlayerController` / `playerProvider`: cola, aleatorio, repetir, temporizador |
| `features/music/player/player_ui.dart` (588) | `PlayerHost` (l. 20), `MiniPlayer` (l. 103), `FullPlayer` (l. 197), `MediaModeToggle` (botón Audio/Video), `showQueue`, `showSleepTimer` |

### Música: pantallas
| Archivo | Contenido |
|---|---|
| `features/music/presentation/music_screens.dart` (498) | `MusicHomeScreen` (l. 23), `RankingsScreen` (l. 177), `LibraryScreen` (l. 198), `PlaylistScreen` (l. 260), `SearchScreen` (l. 397), `_ArtistRow`, `ArtistScreen`, `_TrackList` |
| `features/music/presentation/music_widgets.dart` (348) | `formatDuration`, `Artwork`, `PlaylistCover`, `SectionTitle`, `TrackTile` (l. 112), `showTrackMenu` (l. 172), `showAddToPlaylist`, `askPlaylistName` |

### Social
| Archivo | Contenido |
|---|---|
| `features/social/data/social_models.dart` (134) | `Profile`, `ProfileStats`, `Story`, `Post`, `Comment`, `Conversation`, `Message`, `Suggestion` |
| `features/social/data/social_repository.dart` (434) | Contrato `SocialRepository` + `SupabaseSocialRepository` (l. 57) |
| `features/social/data/social_providers.dart` (181) | Providers de perfil, seguidores, feed, historias, comentarios, chats, `suggestionsProvider` + `pickSuggestionSeeds`, `SocialActions` (l. 112) |
| `features/social/presentation/social_screens.dart` (250) | `SocialHomeScreen`, `_Feed`, `_StoriesRow`, `PeopleSearchScreen` |
| `features/social/presentation/social_widgets.dart` (572) | `UserAvatar`, `SongChip`, `showSongSheet` (l. 112), `pickTrack`, `pickImage`, `timeAgo`, `SocialGuard` (l. 312), `PostCard` (l. 332), `showComments` (l. 426), `SuggestionCard` (l. 512) |
| `features/social/presentation/create_screen.dart` (278) | `CreatePostScreen`: crear publicación o historia |
| `features/social/presentation/story_viewer.dart` (243) | `StoryViewerScreen`, `parseHexColor` |
| `features/social/presentation/messages_screens.dart` (226) | `MessagesScreen` (lista), `ChatScreen` (l. 83) |
| `features/social/presentation/profile_screens.dart` (338) | `ProfileScreen`, `UserProfileScreen`, `_ProfileBody`, `EditProfileScreen` (l. 237) |

### Ajustes
| Archivo | Contenido |
|---|---|
| `features/settings/settings_screen.dart` (154) | `SettingsScreen`: apariencia y paletas (`_PaletteTile`) |

## Rutas (`core/router.dart`)

Barra inferior (`StatefulShellBranch`): `/musica`, `/musica/rankings`,
`/musica/biblioteca` (+ `lista/:id`), `/musica/buscar` (+ `artista/:id`), `/social`, `/social/crear`,
`/social/mensajes`, `/social/perfil`.
Pantallas sueltas: `/login`, `/ajustes`, `/social/buscar`, `/social/perfil/editar`,
`/social/u/:id`, `/social/mensajes/:id`, `/historias/:index`.

## Otros archivos

- `supabase/migrations/`: SQL de tablas y permisos (`*_init.sql` música, `*_social.sql` social).
- `test/`: pruebas; `fakes.dart` y `fake_social.dart` son dobles de prueba.
- `.github/workflows/android-apk.yml`: compila el APK en GitHub Actions.
- `.github/dependabot.yml`: PR diario si hay versión nueva de `youtube_explode_dart` o de NewPipe Extractor.
- `android/app/src/main/kotlin/.../NewPipeBridge.kt` + `SimpleDownloader.kt`: NewPipe Extractor (versión en `android/app/build.gradle.kts`).
- `env.json` (no se sube): claves; ver README.

## Convenciones

- Patrón por feature: `data/` (modelos, repositorio, providers) + `presentation/` (pantallas y widgets).
- Acceso a datos siempre vía providers de Riverpod; las acciones que modifican datos
  van en `LibraryActions` / `SocialActions`.
- Sin Supabase la app funciona en modo local (`LocalLibraryRepository`); lo social
  se oculta con `SocialGuard`.

## Comandos

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d chrome --dart-define-from-file=env.json
```
