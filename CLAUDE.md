# MusicApp: guía para Claude

App de música + red social estilo Instagram. **Flutter** (web, Android, escritorio),
estado con **Riverpod**, rutas con **go_router**, backend **Supabase**, música desde
**YouTube** (en Android: YouTube Music vía NewPipe, solo audio con portada del álbum;
en la web: Data API v3 + `youtube_player_iframe`). UI y textos en español.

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
| `core/crash_report.dart` (60) | `showLastCrash()`: si la app se cerró de golpe (Android), muestra el error guardado con botón Copiar |
| `core/messenger.dart` (12) | `appMessenger`, `showAppMessage()`: avisos (SnackBar) desde cualquier parte |
| `core/router.dart` (180) | `routerProvider` (GoRouter): todas las rutas, redirección a login, barra inferior |
| `core/theme/app_themes.dart` (150) | `AppPalette`, lista de paletas de color, `paletteById()` |
| `core/theme/theme_controller.dart` (30) | `themeControllerProvider`: paleta elegida (guardada) |
| `core/theme/appearance_controller.dart` (49) | `appearanceProvider`: Sistema/Claro/Oscuro + negro puro OLED |
| `shared/app_shell.dart` (116) | `AppShell` (barra inferior), `TopActions`, `ComingSoon` |
| `shared/app_sheet.dart` (310) | `showAppSheet` (ventana flotante centrada, en el navegador raíz: encima de la barra inferior y del mini reproductor), `SheetHeader`, `SheetAction`, `StaggeredIn` (entrada escalonada) |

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
| `features/music/data/youtube_direct_source.dart` (420) | `YoutubeDirectSource`: "modo personal" sin API ni cuota. En Android busca canciones y artistas en YouTube Music (NewPipe), `related` = radio de YouTube Music, `relatedArtists` (Deezer), `_songTrack`; en escritorio, videos con `youtube_explode_dart`. `audioLinks()` (NewPipe primero, luego reservas) |
| `features/music/data/newpipe_streams.dart` (100) | `MediaLink`, `StreamSet`, `NewPipeStreams`: canal `musicapp/newpipe` hacia NewPipe Extractor (Android): `fetch` (enlaces), `musicSearch`, `radio` |
| `features/music/data/artwork.dart` (205) | `sizedArtwork`, `youtubeSongArt`, `normalizeName`, `sameSong`, `CoverArtService` (portadas en alta de Deezer/Apple), `artworkOverridesProvider` (portadas mejores guardadas por canción), `trackArtworkProvider` |
| `features/music/data/download_repository.dart` (300) | Descargas sin internet: `DownloadRepository` (archivos e índice), `downloadsProvider` / `DownloadController` (`download`, `downloadAll`, `remove`, `localAudio`), `formatBytes` |
| `features/music/data/library_repository.dart` (373) | `Playlist`, `LibraryRepository` → `SupabaseLibraryRepository` (l. 58) y `LocalLibraryRepository` (l. 239, sin cuenta); favoritos, listas, historial |
| `features/music/data/music_providers.dart` (300) | Providers: `backgroundAudioProvider`, `musicSourceProvider` (**aquí se cambia la fuente**: directa en móvil, API en web), `topTracksProvider`, `searchQuery/ResultsProvider`, `artistResultsProvider`, `relatedArtistsProvider`, `recommendationsProvider` ("Elegido para ti"), `artistTracksProvider`, `libraryRepositoryProvider`, `playbackEngineProvider` (solo audio en Android), `PlayerDeps` (+ portada mejor al sonar), favoritos/listas/recientes, `LibraryActions` |

### Música: reproductor
| Archivo | Contenido |
|---|---|
| `features/music/player/playback_engine.dart` (55) | Contrato `PlaybackEngine` (`showsVideo`, `problem`), `EngineStatus`, `RemoteControls` (siguiente/anterior y corazón de la notificación) |
| `features/music/player/audio_engine.dart` (380) | `BackgroundAudio` (audio_service: segundo plano y notificación: anterior · play · siguiente · corazón; vista pequeña con índices 0-2 por EMUI), `AudioEngine` (just_audio, solo audio; archivo local si está descargada) |
| `features/music/player/youtube_engine.dart` (135) | `YoutubeEngine` (IFrame, web); `UnsupportedEngine` (Windows/Linux) |
| `features/music/player/player_controller.dart` (340) | `PlaybackState`, `LoopMode`, `PlayerController` / `playerProvider`: cola, aleatorio, repetir, temporizador, `syncFavorite` |
| `features/music/player/player_ui.dart` (1240) | `PlayerHost` (animación abrir/cerrar con resorte y arrastre, portada que viaja), `_AlbumArt`, `MiniPlayer`, `FullPlayer` (se acomoda al alto de la pantalla), `showQueue`, `showSleepTimer` (`_SleepTimerSheet`, pastillas y anillo) |

### Música: pantallas
| Archivo | Contenido |
|---|---|
| `features/music/presentation/music_screens.dart` (650) | `MusicHomeScreen` ("Elegido para ti"), `RankingsScreen`, `LibraryScreen` (+ Descargas), `PlaylistScreen` (también Favoritos y Descargas; descargar lista), `SearchScreen` (Canciones, Artistas, Artistas relacionados), `_ArtistRow`, `ArtistScreen`, `_TrackList` |
| `features/music/presentation/music_widgets.dart` (420) | `formatDuration`, `Artwork`, `artworkProvider`, `PlaylistCover`, `SectionTitle`, `TrackTile` ("Canción · artista"), `showTrackMenu`, `showAddToPlaylist`, `askPlaylistName` |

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
- `android/app/src/main/kotlin/.../NewPipeBridge.kt` + `SimpleDownloader.kt`: NewPipe Extractor (versión en `android/app/build.gradle.kts`): `streams`, `musicSearch`, `radio`.
- `android/app/src/main/kotlin/.../CrashLog.kt`: guarda el error de un cierre inesperado (canal `musicapp/crash`).
- `android/app/src/main/res/raw/keep.xml`: evita que al compilar se borren los íconos de la notificación (sin él, en Android 9 los botones no se ven). Íconos en PNG en `res/drawable-*dpi/ic_stat_music.png` e `ic_notif_favorite*.png` (no usar vectores: en EMUI de Huawei los íconos vectoriales en la notificación pueden cerrar la app).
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
