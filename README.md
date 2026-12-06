# Music App

App de música con una sección social estilo Instagram. Hecha en Flutter para
web, Android y escritorio (iOS más adelante), con Supabase como backend y
YouTube como primera fuente de música.

## Estructura

```
lib/
  core/                 configuración, rutas y temas de color
  features/
    auth/               registro e inicio de sesión con correo
    music/data/         MusicSource (contrato) + YoutubeMusicSource
    music/presentation/ Inicio, Rankings, Biblioteca, Buscar, mini reproductor
    social/presentation/ Inicio social, Mensajes, Crear, Perfil
    settings/           Ajustes (temas)
  shared/               barra inferior, botones comunes
supabase/migrations/    tablas y permisos de la base de datos
```

**Fuente de música intercambiable:** todo el resto de la app trabaja con
`Track` y `MusicSource` (`lib/features/music/data/music_source.dart`). Para
usar otra fuente (Apple Music, Spotify, Audius...) se crea otra clase que
cumpla `MusicSource` y se cambia en `music_providers.dart`.

## Cómo correrla

1. Instala [Flutter](https://docs.flutter.dev/get-started/install) (3.50 o superior).
2. Consigue las claves (todas gratis):
   - **YouTube:** en [Google Cloud Console](https://console.cloud.google.com/)
     crea un proyecto, activa *YouTube Data API v3* y crea una *API key*.
   - **Supabase:** crea un proyecto en [supabase.com](https://supabase.com).
     En *Project Settings > API* copia la *Project URL* y la *publishable key*.
3. En Supabase, abre *SQL Editor*, pega el contenido de
   `supabase/migrations/20261206000000_init.sql` y ejecútalo.
4. Crea un archivo `env.json` en la raíz (no se sube a GitHub):

   ```json
   {
     "SUPABASE_URL": "https://xxxx.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_...",
     "YOUTUBE_API_KEY": "AIza...",
     "DEFAULT_REGION": "PE"
   }
   ```

5. Ejecuta:

   ```bash
   flutter pub get
   flutter run -d chrome --dart-define-from-file=env.json     # web
   flutter run -d android --dart-define-from-file=env.json    # Android
   flutter run -d windows --dart-define-from-file=env.json    # Windows
   ```

Sin `SUPABASE_URL` la app abre sin pedir cuenta (útil para probar la parte de
música). Sin `YOUTUBE_API_KEY` las listas de canciones muestran un aviso.

## Límites de YouTube

- El reproductor de YouTube debe estar visible: no hay audio en segundo plano
  ni descargas.
- Cuota gratis: 10,000 unidades al día; una búsqueda cuesta 100.
- El reproductor embebido funciona en web, Android e iOS. En escritorio
  (Windows, Linux) se resolverá en el paso 3.

## Pruebas

```bash
flutter analyze
flutter test
```
