# MusicApp: guía para Claude

App **Veyra** (nombre visible; el código y el repo siguen como `music_app`/MusicApp): app de música + red social estilo Instagram. **Flutter** (web, Android, iPhone, escritorio),
estado con **Riverpod**, rutas con **go_router**, backend **Supabase**, música desde
**YouTube** (en Android: YouTube Music vía NewPipe, solo audio con portada del álbum;
en iPhone: `youtube_explode_dart` + just_audio, solo audio, sin NewPipe ni karaoke;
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
| `main.dart` (90) | `main()`: init Supabase; widget raíz `MusicApp` (aplica tema, vigila `accountSyncProvider` y `nowPlayingSyncProvider`, anota "visto por última vez" al salir de la app, revisa actualizaciones 1 vez al día) |
| `core/config.dart` (17) | `AppConfig`: claves por `--dart-define` (`hasSupabase`, `hasYoutube`, `defaultRegion`) |
| `core/crash_report.dart` (60) | `showLastCrash()`: si la app se cerró de golpe (Android), muestra el error guardado con botón Copiar |
| `core/messenger.dart` (25) | `appMessenger`, `showAppMessage()`: avisos (SnackBar, con acción opcional p. ej. Deshacer) desde cualquier parte |
| `core/account_sync.dart` (90) | `accountSyncProvider`: al iniciar sesión crea el perfil si falta, trae/guarda tema y apariencia en la cuenta y borra archivos vencidos |
| `core/updater.dart` (150) | `Updater` / `updaterProvider`: revisa GitHub Releases (`build-N`), `newestRelease`, `newerReleases` (todas las que faltan), `releaseNotes`, `ReleaseNote`/`NoteKind` (Nuevo/Mejora/Corrección), `checkOnStart` (ventana la 1.ª vez, luego aviso diario), `install` (ota_update abre el instalador; antes y al abrir la app, `removeDownloadedApks` borra los APK viejos de `files/ota_update`, que ota_update nunca borra); notas solo para un sistema con `Corrección (iPhone): …` / `Mejora (Android): …` (`NotePlatform`, `currentNotePlatform`): el otro sistema no las ve ni recibe aviso si la versión solo traía eso; en iPhone busca el `.ipa` (`updateFileSuffix`) y solo abre la descarga para Sideloadly (`selfInstallSupported` = solo Android); `installedVersionProvider` |
| `core/app_icon.dart` (110) | Ícono de la app elegible (Ajustes > Personaliza): `AppIconOption`, `appIcons` (6 planos + 6 neón; imágenes en `assets/app_icons/`), `appIconProvider` / `AppIconController` (canal `musicapp/icon`; Android cambia el ícono al salir de la app, `applyPending`; iPhone `setAlternateIconName`) |
| `core/tv.dart` (40) | `isTv` / `detectTv()` (canal `musicapp/app`, `isTv`): Android TV / Google TV. En la TV solo hay música: sin Social (`socialRepositoryProvider` = null, el router manda `/social…` a `/musica`), sin descargas, karaoke, ícono elegible ni desenfoques; pruebas con `debugIsTv` |
| `core/push.dart` (110) | `pushSyncProvider`: avisos push con Firebase (solo Android; sin `google-services.json` no hace nada): guarda el código del celular en `push_tokens`, abre la ruta del aviso al tocarlo, aviso abajo con la app abierta; `forgetPushToken` (al cerrar sesión) |
| `core/router.dart` (180) | `routerProvider` (GoRouter): todas las rutas, redirección a login, barra inferior; `hidesMiniPlayer` (dentro de un chat no se ve el mini reproductor) |
| `core/theme/app_themes.dart` (420) | `AppPalette` (`toTheme` con `glass`: pantallas transparentes, tarjetas translúcidas, flecha de volver en círculo de vidrio; con `glass.neon`: bordes y brillos del color; `secondary`, `lightAccent`/`accentFor`), `appPalettes` (6 colores de los íconos planos: Violeta, Grafito, Índigo, Menta, Naranja, Azul; en claro el fondo lleva color), `neonPalettes` (6 de los íconos neón), `paletteById()` (pasa los colores viejos al más parecido), `neonPaletteById()` |
| `core/theme/theme_controller.dart` (60) | `themeControllerProvider`: paleta elegida (guardada); `neonPaletteProvider`: color del tema Neón (aparte) |
| `core/theme/appearance_controller.dart` (130) | `appearanceProvider`: Sistema/Claro/Oscuro + negro puro OLED + estilo Cristal (`glass`), Neón (`neon`, `neonOn` solo con Cristal, `effectiveMode` siempre oscuro; `setStyle`) y "Reducir transparencia" (se guardan en la cuenta) |
| `shared/layout.dart` (20) | `isTablet` (lado corto ≥ 700: iPad/tablet), `tabletSidebarWidth`, `tabletMiniWidth`. En celulares nada cambia. La TV (960 × 540 puntos) también cuenta como tablet |
| `shared/tv_frame.dart` (280) | Control remoto: `TvFrame` (margen de la TV, borde alrededor de lo seleccionado en cualquier pantalla, arriba/abajo salen de las cajas de texto), `TvShell` (izquierda/derecha entre la barra lateral y el contenido) |
| `shared/app_shell.dart` (310) | `AppShell` (barra inferior; en tablet, barra lateral `_Sidebar` (no se achica con el teclado: si no, se restaba dos veces), pastilla del ícono centrada (globito de no leídos) con logo, pestañas, cambio Música/Social, `sidebarExtra` = `SidebarPlaylists` y Ajustes), `ShellDestination` (`wrapIcon` para el globito de no leídos; `opens` = botón que abre otra pantalla en vez de pestaña), `TopActions`, `ComingSoon` |
| `shared/glass.dart` (450) | Estilo Cristal: `GlassTheme` (extensión del tema; `pureBlack` = Negro puro en Cristal; `neon` = tema Neón: borde y brillo del color en `GlassSurface`, dos luces en `GlassBackdrop`), `GlassIcon` (ícono de vidrio sin círculo: aleatorio/anterior/siguiente/repetir del reproductor), `GlassSurface` (vidrio con desenfoque propio, borde y reflejo; sólido con Reducir transparencia; `always` = vidrio también en Clásico, `neutral` = tinte negro/blanco en vez del color del tema), `GlassIconButton` (círculo de vidrio; en Clásico, el botón de siempre), `GlassCircle`, `PressScale`, `GlassBackdrop` (fondo degradado de toda la app), `AppCard` (tarjeta de vidrio en Cristal, sólida en Clásico) |
| `shared/app_sheet.dart` (330) | `showAppSheet` (ventana flotante centrada, en el navegador raíz: encima de la barra inferior y del mini reproductor; con `frostedSheets` (reproductor completo abierto) es de vidrio neutro; siempre desenfoca lo de atrás salvo con Reducir transparencia), `SheetHeader`, `SheetAction`, `StaggeredIn` (entrada escalonada) |

### Auth
| Archivo | Contenido |
|---|---|
| `features/auth/auth_providers.dart` (16) | `supabaseProvider`, `authStateProvider`, `currentUserProvider` |
| `features/auth/login_screen.dart` (160) | `LoginScreen`: registro e inicio de sesión con correo |

### Música: datos
| Archivo | Contenido |
|---|---|
| `features/music/data/music_source.dart` (98) | Modelo `Track`, `MusicSourceCapabilities`, contrato abstracto `MusicSource`, `Artist`, `ArtistCatalog`, `Album`, `AlbumCatalog` (`supportsAlbums`, `searchAlbums`, `artistAlbums`, `albumTracks`, `albumOf`) |
| `features/music/data/youtube_music_source.dart` (172) | `YoutubeMusicSource` (API oficial, solo web y rankings), `cleanTitle`, `cleanArtist`, `parseIsoDuration`, `MusicSourceException` |
| `features/music/data/youtube_direct_source.dart` (420) | `YoutubeDirectSource`: "modo personal" sin API ni cuota. Catálogo (`_catalog`) = NewPipe en Android o `catalog` (`YoutubeMusicClient`) en iPhone/computadora; si YouTube Music falla en iPhone, busca videos. En Android busca canciones y artistas en YouTube Music (NewPipe), `related` = radio de YouTube Music, `relatedArtists` (Deezer), `suggestions` (sugerencias al escribir), álbumes (`searchAlbums`, `artistAlbums`, `albumTracks` con la portada del álbum, `albumOf` = nombre por Deezer + búsqueda en YouTube Music), `albumFromMap`, `_songTrack`; en escritorio, videos con `youtube_explode_dart`. `audioLinks()` (NewPipe primero, luego el cliente visionOS (`_visionOsLinks`, como NewPipe: m4a completo sin código anti-bots; vía principal en iPhone), luego el cliente iOS de YouTube: HLS de solo audio (`hlsAudioPlaylist`) y m4a directo, luego reservas) |
| `features/music/data/youtube_music_client.dart` (330) | `MusicCatalog` (contrato del catálogo de YouTube Music: `musicSearch`, `suggestions`, `radio`, `albumTracks`, `artistAlbums`; lo cumplen NewPipe y este cliente), `YoutubeMusicClient`: YouTube Music leído desde Dart (InnerTube, cliente WEB_REMIX, en `youtubei.googleapis.com`) para iPhone y computadora; `parse*` estáticos (probados en `test/youtube_music_client_test.dart`) |
| `features/music/data/newpipe_streams.dart` (110) | `MediaLink`, `StreamSet`, `NewPipeStreams`: canal `musicapp/newpipe` hacia NewPipe Extractor (Android): `fetch` (enlaces), `musicSearch` (+ `music_albums`), `suggestions`, `radio`, `albumTracks`, `artistAlbums` |
| `features/music/data/artwork.dart` (205) | `sizedArtwork`, `youtubeSongArt`, `normalizeName`, `sameSong`, `CoverArtService` (portadas en alta de Deezer/Apple), `artworkOverridesProvider` (portadas mejores guardadas por canción), `trackArtworkProvider` |
| `features/music/data/lyrics.dart` (170) | Letras: `LyricLine`, `Lyrics` (`lineAt`), `parseLrc`, `LyricsService` (LRCLIB: `/api/get` y luego `/api/search`), `lyricsProvider` |
| `features/music/data/download_repository.dart` (330) | Descargas sin internet: `DownloadRepository` (archivos e índice), `downloadsProvider` / `DownloadController` (`download`, `downloadAll`, `remove`, `localAudio`; anota cada descarga en la cuenta), `missingDownloadsProvider` (descargadas en otro celular), `downloadsSupportedProvider` (Android e iPhone; en iPhone solo m4a; rutas guardadas se reubican por nombre porque iOS cambia la carpeta al actualizar), `formatBytes` |
| `features/music/data/library_repository.dart` (410) | `Playlist`, `LibraryRepository` → `SupabaseLibraryRepository` y `LocalLibraryRepository` (sin cuenta); favoritos, listas, historial, `savedDownloads` (tabla `user_downloads`), "No me interesa" (`notInterested`, `markNotInterested` → `NotInterestedUndo`, `undoNotInterested`; tabla `not_interested`) |
| `features/music/data/music_providers.dart` (300) | Providers: `backgroundAudioProvider`, `musicSourceProvider` (**aquí se cambia la fuente**: directa en móvil, API en web), `topTracksProvider`, `searchQuery/ResultsProvider`, `searchSuggestionsProvider`, `recentSearchesProvider`, `artistResultsProvider`, `relatedArtistsProvider`, `recommendationsProvider` ("Elegido para ti"; sin las de `notInterestedProvider`), `artistTracksProvider`, álbumes (`albumsSupportedProvider`, `albumResultsProvider`, `artistAlbumsProvider`, `albumTracksProvider`, `albumOfProvider`), `libraryRepositoryProvider`, `playbackEngineProvider` (solo audio en Android), `PlayerDeps` (+ portada mejor al sonar), favoritos/listas/recientes, `LibraryActions` |

### Música: reproductor
| Archivo | Contenido |
|---|---|
| `features/music/player/youtube_stream_source.dart` (110) | `YoutubeChunkedSource` (audio de googlevideo pedido por pedazos de 512 KB con `Range`, como las descargas: evita el "Source error" de YouTube), `youtubeRangeRequest` (enlaces de NewPipe: POST `x\0` + `rn` + cabeceras WEB, como el reproductor de NewPipe; `MediaLink.postRequests`), `youtubeAudioSource` (en iPhone: enlace directo, sin el servidor local de just_audio, que iOS mata al suspender la app) |
| `features/music/player/playback_engine.dart` (58) | Contrato `PlaybackEngine` (`showsVideo`, `problem`, `close` = detener y quitar notificación), `EngineStatus`, `RemoteControls` (siguiente/anterior y corazón de la notificación) |
| `features/music/player/audio_engine.dart` (380) | `BackgroundAudio` (audio_service: segundo plano y notificación: anterior · play · siguiente · corazón; vista pequeña con índices 0-2 por EMUI; `onTaskRemoved`: al cerrar la app desde recientes se detiene), `AudioEngine` (just_audio, solo audio; archivo local si está descargada; `_checkEnd`: en iPhone da la canción por terminada si el contador pasa del final, porque AVPlayer a veces no avisa) |
| `features/music/player/youtube_engine.dart` (135) | `YoutubeEngine` (IFrame, web); `UnsupportedEngine` (Windows/Linux) |
| `features/music/player/player_controller.dart` (370) | `PlaybackState`, `LoopMode`, `PlayerController` / `playerProvider`: cola, aleatorio, repetir, temporizador, `syncFavorite`, `reloadCurrent` (reabrir donde iba), `close` (cerrar el mini reproductor, sin aviso) |
| `features/music/player/lyrics_screen.dart` (450) | `showLyrics`, `LyricsScreen` (botón Letra del reproductor): letra sincronizada tipo Apple Music (`_SyncedLyrics`: línea actual grande, las demás atenuadas/borrosas, se mueve sola, tocar = saltar), `_PlainLyrics`, `_Interlude`, `_Controls`; botón Compartir → `_SelectLines` (hasta 5 líneas) |
| `features/music/player/lyrics_share.dart` (230) | `showShareLyrics` (ventana: Dentro de la app = historia con la tarjeta vía `/crear?tipo=historia` + `extra`; Aplicación externa = `share_plus`), `LyricsCard` (tarjeta 9:16, se guarda como PNG 1080 px) |
| `features/music/player/player_ui.dart` (1300) | `PlayerHost` (`hideMini` esconde el mini y su portada (`_closed`: el resorte se deja exacto en 0 o 1 al terminar); animación abrir/cerrar con resorte y arrastre, portada que viaja; deslizar el mini hacia abajo lo cierra), `_AlbumArt`, `_ArtCarousel` (abierto del todo: portada deslizable con la cola, asoma la siguiente; `_QueueArt`), `closePlayer`, `MiniPlayer` (con X; cápsula de vidrio en Cristal), `FullPlayer` (se acomoda al alto de la pantalla; en Cristal: portada desenfocada en vivo de fondo `BlurredArtBackground` (también la usa la letra), `artColorProvider`, también con Reducir transparencia en versión liviana; `_PlayButton` (único con círculo de vidrio), `_PlayerButton` (`bare`: sin círculo, con `GlassIcon`; acentos con el color de la portada, o del tema en Neón), `_FirmTap` (corazón: responde aunque el dedo tiemble, por Huawei), `_ProgressBar` (línea de tiempo pareja sin bolita, como Apple Music)); en Clásico los botones son los normales (sin vidrio); en tablet horizontal, dos columnas (portada + `_UpNextStrip` / controles + `_LyricsPeek`), `showQueue`, `showSleepTimer` (`_SleepTimerSheet`, pastillas y anillo) |

### Música: karaoke (solo Android ARM)
| Archivo | Contenido |
|---|---|
| `features/music/karaoke/karaoke_controller.dart` (330) | `karaokeProvider` / `KaraokeController`: modelo Spleeter de sherpa-onnx (se descarga la 1.ª vez, ~35 MB), `prepare` (descarga → WAV (Kotlin) → separa voz/música → m4a, una vez por canción, solo descargadas; leer y separar van a la vez: Kotlin escribe la cabecera al primer audio y `<wav>.done` al terminar, la separación usa `growing`; voz y música se guardan en paralelo), `enable`/`setVoice`/`disable` (voz en vivo con `LiveVoice`: el reproductor toca `musica.m4a` y la voz suena aparte, el volumen cambia al instante; si falla, mezcla en caché como antes; `fileFor` la usa el motor de audio), IA con 4 hilos en celulares de 6+ núcleos, `KaraokeTimes`/`lastPrepare` (cuánto tardó cada paso), se apaga al cambiar de canción; `removeTrack`/`removeModel`/`removeAll` (Almacenamiento); `_extractModel` y `separateInBackground` mandan al isolate solo datos simples (si el cierre ve el controlador, falla); `KaraokeState`, `karaokeKey`, `supported` |
| `features/music/karaoke/live_voice.dart` (90) | `LiveVoice`: segundo `AudioPlayer` (sin foco de audio) con la voz, sigue al principal (play, pausa, saltos, corrige desfase > 80 ms); `setVolume` al instante |
| `features/music/karaoke/separator.dart` (330) | FFI a `libsherpa-onnx-c-api.so` (`Spleeter`), `separateFile` / `separateInBackground` (por trozos de 20 s con 1 s de cruce, en un isolate; `SeparationJob.growing` = el WAV aún se está escribiendo), `mixInBackground` |
| `features/music/karaoke/wav.dart` (150) | `WavReader` / `WavWriter` (PCM 16 bits, por partes) |
| `features/music/karaoke/karaoke_ui.dart` (300) | `KaraokeButton` (micrófono flotante en la letra), `KaraokeBar` (volumen de la voz), `openKaraoke` (aviso de rendimiento y batería, pedir descarga, preparar, encender/apagar) |

### Música: pantallas
| Archivo | Contenido |
|---|---|
| `features/music/presentation/music_screens.dart` (650) | `MusicHomeScreen` (`_LibraryShortcuts`: tarjeta Favoritos + fila "Tus listas"; "Elegido para ti"), `SidebarPlaylists` (listas en la barra lateral de tablet), `RankingsScreen`, `LibraryScreen` (+ Descargas), `PlaylistScreen` (también Favoritos y Descargas; descargar lista; compartir en Social; bajar lo descargado en otro celular), `SearchScreen` (búsqueda en vivo, sugerencias tipo YouTube, búsquedas recientes; Canciones, Artistas, Álbumes, Artistas relacionados), `_ArtistRow`, `ArtistScreen` (+ fila de álbumes), `_TrackList` |
| `features/music/presentation/album_screens.dart` (250) | `AlbumRow` (fila de álbumes en la búsqueda y en el artista), `AlbumScreen` (ruta `/musica/buscar/album/:id`), `albumLocation`, `openAlbum`, `goToAlbum` ("Ir al álbum") |
| `features/music/presentation/music_widgets.dart` (420) | `formatDuration`, `Artwork`, `artworkProvider`, `PlaylistCover`, `SectionTitle`, `TrackTile` ("Canción · artista"), `showTrackMenu` (+ "Ir al álbum", "Enviar a…", "No me interesa"), `showAddToPlaylist`, `askPlaylistName` |

### Social
| Archivo | Contenido |
|---|---|
| `features/social/data/social_models.dart` (330) | `Profile`, `ProfileStats`, `Story`, `Post`, `SharedPlaylist`, `StoryLayer` (texto/sticker movible, posición 0-1), `Comment`, `Conversation`, `MessageKind`, `Message`, `MusicMatch`, `Suggestion` |
| `features/social/data/social_repository.dart` (1000) | Contrato `SocialRepository` + `SupabaseSocialRepository`: perfiles (embed `tracks!profiles_favorite_track_id_fkey`), seguidores, historias vistas, publicaciones, chat (bucket privado `chat`, enlaces temporales, reacciones, visto, no leídos), `touchLastSeen`, `setNowPlaying`/`nowPlaying` (+ `nowPlayingFrom`), notificaciones (`savePushToken`, `notifications`, `pushPrefs`, `setChatMuted`), `cleanupOldFiles`; helpers `cleanPeopleQuery`, `sortPeopleResults`, `sortStoryGroups`, `mediaPathFromUrl`, `mimeFor` |
| `features/social/data/now_playing.dart` (75) | "Escuchando ahora": `nowPlayingProvider(userId)`, `shareNowPlayingProvider` (Ajustes > Cuenta), `nowPlayingSyncProvider` (escribe en `profiles.now_playing` al cambiar de canción o pausar; lo vigila el widget raíz) |
| `features/social/data/notifications.dart` (40) | `activityProvider`, `unreadActivityProvider` (puntito de la campana), `pushPrefsProvider`, `chatMutedProvider` |
| `features/social/data/chat_realtime.dart` (170) | `ChatRealtime` / `chatRealtimeProvider`: canal Realtime del chat (en línea, escribiendo, "Escuchar juntos"), `ListenState` |
| `features/social/data/social_providers.dart` (370) | Providers de perfil, seguidores/seguidos, perfil musical, feed, publicación, historias, quién vio, comentarios, chats, reacciones, `unreadTotalProvider`, `suggestionsProvider` + `pickSuggestionSeeds`, `SocialActions` |
| `features/social/presentation/social_screens.dart` (300) | `SocialHomeScreen`, `_Feed`, `_StoriesRow` (anillo gris si ya viste), `PeopleSearchScreen` (en vivo) |
| `features/social/presentation/social_widgets.dart` (1200) | `UserAvatar`, `SongChip`, `showSongSheet`, `pickTrack`, `pickImage` (comprime a 1280 px), `timeAgo`, `SocialGuard`, `PostCard` (doble toque ❤️, capas, menú), `SharedPlaylistCard`, `showComments` (borrar/responder), `showPeopleSheet`, `PersonTile`, `showShareSheet` ("Enviar a…"), `friendlyError`, `ErrorView`, `EmptyState`, `SkeletonList`, `UnreadBadge`, `SuggestionCard` |
| `features/social/presentation/story_layers.dart` (510) | `LayersView` (dibuja y deja mover/agrandar/girar/borrar textos y sticker de música), `LayerContent`, `editTextLayer` (color, fondo, letra) |
| `features/social/presentation/create_screen.dart` (390) | `CreatePostScreen` (ruta `/crear`, pantalla completa y siempre oscura; `initialImage` = imagen ya lista, por `extra` de la ruta): publicación o historia con el editor de capas; X con "¿Descartar?" |
| `features/social/presentation/activity_screen.dart` (140) | `ActivityButton` (campana en Social), `ActivityScreen` (`/social/actividad`: seguidores, me gusta, comentarios) |
| `features/social/presentation/avatar_crop.dart` (230) | `cropAvatar` (mover/agrandar la foto dentro del círculo antes de subirla; JPEG 512 px), `cropRectFor`, `clampCropOffset`, `coverScale` |
| `features/social/presentation/story_viewer.dart` (510) | `StoryViewerScreen` (capas, música de fondo, deslizar para cerrar, borrar, quién la vio), `parseHexColor` |
| `features/social/presentation/messages_screens.dart` (1650) | `MessagesScreen` (no leídos), `ChatScreen` estilo Instagram: burbujas, responder deslizando, reacciones, fotos/archivos/notas de voz (máx. 10 MB), canciones, publicaciones, visto, escribiendo, Escuchar juntos (en el +); botón ⋮ → `ChatInfoScreen` (perfil + pestañas Fotos/Audios/Archivos, `chatMedia`) |
| `features/social/presentation/profile_screens.dart` (700) | `ProfileScreen`, `UserProfileScreen`, `_ProfileBody` (@usuario, "Te sigue"), `_MusicProfile` (top artistas, compatibilidad), `FollowListScreen`, `PostScreen`, `SharedPlaylistScreen`, `EditProfileScreen` |

### Ajustes
| Archivo | Contenido |
|---|---|
| `features/settings/settings_screen.dart` (950) | `SettingsScreen`: tarjeta de perfil, Personaliza ("Tema y apariencia" en una sola ventana: estilo Clásico/Cristal/Neón, modo, Negro puro y Reducir transparencia; Color (los neón con Neón) con vistas previas; Ícono de la app), Tu cuenta (Notificaciones, Escuchando ahora), En este celular (Almacenamiento, Actualizaciones), Cerrar sesión. `_Panel` + `_ThemePanel`, `_ColorPanel`, `_IconPanel`, `_NotificationsPanel`: en celular abren ventana centrada (`showAppSheet`); en tablet, a la derecha (dos paneles); `_StyleTile`, `_PaletteTile` |
| `features/settings/storage_screen.dart` (430) | `StorageScreen` (ruta `/ajustes/almacenamiento`): total y barra por partes, canciones descargadas (borrar una o todas; lista desplegable, `_Section.collapsible`, igual que karaoke), karaoke (modelo y canciones preparadas), caché (`clearCache`), otros; `storageUsageProvider`, `measureStorage`, `StorageUsage` |
| `features/settings/update_sheet.dart` (230) | `checkForUpdates` (ventana "Actualización disponible": un solo resumen de todas las versiones que faltan (`combinedNotes` en `updater.dart`, sin repetidos), primero 4 novedades + "Y además N mejoras…", y "Ver todos los cambios" (`_NotesSummary`); descarga con progreso; Más tarde), `checkForUpdatesOnStart` (al abrir la app) |

## Rutas (`core/router.dart`)

Barra inferior (`StatefulShellBranch`): `/musica`, `/musica/rankings`,
`/musica/biblioteca` (+ `lista/:id`), `/musica/buscar` (+ `artista/:id`, `album/:id`), `/social`,
`/social/mensajes`, `/social/perfil` (el botón Crear de la barra no es pestaña: abre `/crear`, `ShellDestination.opens`).
Pantallas sueltas: `/login`, `/social/actividad`, `/crear` (editor a pantalla completa, fuera del `PlayerHost`: sin barra ni mini reproductor), `/ajustes` (+ `/ajustes/almacenamiento`), `/social/buscar`, `/social/perfil/editar`,
`/social/u/:id` (+ `red?tab=`), `/social/p/:id`, `/social/lista/:id`, `/social/mensajes/:id`, `/historias/:index`.

## Otros archivos

- `supabase/migrations/`: SQL de tablas y permisos (`*_init.sql` música, `*_social.sql` social, `*_social2.sql` chat, historias vistas, perfil musical, descargas y tema en la cuenta; `*_now_playing.sql` "Escuchando ahora"; `*_notifications.sql` push_tokens, notifications + disparadores, push_prefs, chats silenciados; `*_not_interested.sql` "No me interesa").
- `supabase/functions/send-push/index.ts`: Edge Function (Deno) que manda el aviso por FCM HTTP v1; la llama un Database Webhook al insertar en `notifications`. Pasos en el README.
- `android/app/google-services.json`: config de Firebase (el plugin de Gradle solo se aplica si existe). Canales de aviso `mensajes` y `actividad` en `MainActivity.kt`.
- `test/`: pruebas; `fakes.dart` y `fake_social.dart` son dobles de prueba.
- `.github/workflows/android-apk.yml`: compila a la vez el APK (trabajo `build`) y el IPA sin firmar para Sideloadly (trabajo `ios`, en Mac Intel `macos-26-intel`, porque las Mac ARM se quedaban sin cupo; no espera a Android). En `main`, el trabajo `release` (espera a los dos) publica la versión `build-N` con ambos archivos; si el IPA falla, publica el APK solo y al reintentar el IPA lo agrega. Firma fija con los secretos `ANDROID_KEYSTORE_BASE64` y `ANDROID_KEYSTORE_PASSWORD` (alias `musicapp`, crea `android/key.properties`); número de versión = `github.run_number` (el mismo de `build-N`, lo usa "Buscar actualizaciones"). Notas de la versión = sección `## Novedades` del PR fusionado (líneas `Nuevo:`, `Mejora:`, `Corrección:`; con `(iPhone)` o `(Android)` antes de los dos puntos si el cambio es de un solo sistema); si no hay, el mensaje del commit. En ramas `claude/**`, el trabajo `preview` publica la APK y la IPA como versión de prueba `prueba-<rama>` (se reemplaza en cada compilación; se baja sin .zip y rápido; el actualizador la ignora porque solo mira `build-N`); al fusionar el PR, `release` la borra.
- `.github/dependabot.yml`: PR diario si hay versión nueva de `youtube_explode_dart` o de NewPipe Extractor.
- `android/app/src/main/kotlin/.../NewPipeBridge.kt` + `SimpleDownloader.kt`: NewPipe Extractor (versión en `android/app/build.gradle.kts`): `streams`, `musicSearch` (canciones, artistas, álbumes), `suggestions`, `radio`, `albumTracks`, `artistAlbums` (pestaña Lanzamientos del canal).
- `android/app/src/main/kotlin/.../PoToken.kt` + `assets/po_token.html`: "código anti-bots" (PO token) de YouTube, como en la app NewPipe (GPLv3): `PoTokenWebView` (WebView invisible que corre BotGuard) y `PoTokenProviderImpl` (se registra en `NewPipeBridge` con `YoutubeStreamExtractor.setPoTokenProvider`; NewPipe agrega `pot=` a los enlaces). Sin él YouTube corta el audio.
- `android/app/src/main/kotlin/.../MainActivity.kt`: Atrás en la pantalla principal manda la app a segundo plano (`popSystemNavigator`); al destruirse la pantalla (cerrar desde recientes) avisa por el canal `musicapp/app` (`closed`) para detener la música (EMUI no llama a `onTaskRemoved`).
- Android TV: `activity-alias` `.TvLauncher` en `AndroidManifest.xml` (LEANBACK_LAUNCHER) con el banner `res/drawable-xhdpi/tv_banner.png` (320 × 180). Pruebas en `test/tv_test.dart`.
- `android/app/src/main/kotlin/.../KaraokeBridge.kt`: canal `musicapp/karaoke`: `decode` (m4a/webm → WAV 16 bits con MediaCodec) y `encode` (WAV → m4a AAC). El motor de IA viene de los paquetes `sherpa_onnx_android_arm64` / `_armeabi`.
- `tool/karaoke_check.dart`: prueba manual de la separación en escritorio con la librería de sherpa-onnx para Linux.
- `android/app/src/main/kotlin/.../AppIconBridge.kt`: canal `musicapp/icon`: cambia entre los `activity-alias` `.Icon_<id>` del `AndroidManifest.xml` (el LAUNCHER está en los alias, no en `MainActivity`); se aplica al salir de la app. Íconos en `mipmap-*/ic_launcher_<id>.png` (+ `_full` para el adaptable en `mipmap-anydpi-v26`). En iPhone: `AppIcon-<id>.appiconset` y `ALTERNATE_APPICON_NAMES` en `project.pbxproj`.
- `android/app/src/main/kotlin/.../CrashLog.kt`: guarda el error de un cierre inesperado (canal `musicapp/crash`).
- `android/app/src/main/res/xml/network_security_config.xml`: permite `http://127.0.0.1` (el mini servidor local de just_audio para `YoutubeChunkedSource` y enlaces con cabeceras). Sin él, Android 9+ lo bloquea y todo da "(0) Source error".
- `android/app/src/main/res/raw/keep.xml`: evita que al compilar se borren los íconos de la notificación (sin él, en Android 9 los botones no se ven). Íconos en PNG en `res/drawable-*dpi/ic_stat_music.png` e `ic_notif_favorite*.png` (no usar vectores: en EMUI de Huawei los íconos vectoriales en la notificación pueden cerrar la app).
- `ios/`: proyecto de iPhone (`Info.plist`: audio en segundo plano, permisos de micrófono/fotos/cámara, `NSAllowsArbitraryLoads` para el proxy de just_audio; iOS 15; los plugins entran por Swift Package Manager, sin CocoaPods ni `Podfile`).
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
