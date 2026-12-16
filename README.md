# Music App

App de música con una sección social estilo Instagram. Hecha en Flutter para
web, Android, iPhone (IPA para Sideloadly) y escritorio, con Supabase como backend y
YouTube como primera fuente de música.

## Estructura

```
lib/
  core/                 configuración, rutas y temas de color
  features/
    auth/               registro e inicio de sesión con correo
    music/data/         MusicSource (contrato) + YoutubeMusicSource, biblioteca
    music/player/       reproductor: cola, aleatorio, repetir, temporizador
    music/presentation/ Inicio, Rankings, Biblioteca, Buscar, mini reproductor
    social/data/        perfiles, historias, publicaciones, mensajes (Supabase)
    social/presentation/ feed, historias, crear, chat, perfil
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
3. En Supabase, abre *SQL Editor* y ejecuta, en este orden, el contenido de:
   - `supabase/migrations/20261206000000_init.sql`
   - `supabase/migrations/20261207000000_social.sql`
   - `supabase/migrations/20261214000000_social2.sql` (chat con fotos,
     archivos y notas de voz, historias vistas, editor, perfil musical…)

   Si ya tenías la app funcionando, solo ejecuta el archivo nuevo
   (`20261214000000_social2.sql`) una vez. Sin él, Social muestra
   "Falta actualizar la base de datos".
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

Sin `SUPABASE_URL` la app abre sin pedir cuenta y guarda Favoritos, listas e
historial solo en el dispositivo (útil para probar la parte de música). Sin `YOUTUBE_API_KEY` las listas de canciones muestran un aviso.

## Sección Social

Necesita Supabase y una cuenta. Para probarla entre tú y tu hermana: creen
cada uno su cuenta, búsquense con el ícono de personas en Social y síganse.

- **Historias** (duran 24 h) y **publicaciones** con foto o color, texto y una
  canción. Al tocar la canción se abren opciones para reproducirla.
- **Feed**: publicaciones de quienes sigues + "Sugerido para ti", basado en
  los artistas que más escuchas.
- **Mensajes** 1 a 1 en tiempo real; se pueden enviar canciones.
- **Perfil** con canción del momento, seguidores y publicaciones.

## Modo personal (Android): YouTube sin API

En el celular la app lee YouTube directamente, como NewPipe, con la librería
[`youtube_explode_dart`](https://pub.dev/packages/youtube_explode_dart):

- **Búsqueda sin cuota** y con los mismos resultados que YouTube.
- **Solo audio, en segundo plano y con la pantalla apagada**, con
  notificación (anterior, pausa, siguiente) y controles de audífonos.
- Los **rankings** usan la API si hay `YOUTUBE_API_KEY` (cuesta 1 unidad, no
  100); si no, se arman con una búsqueda.
- Es una vía no oficial: va contra las condiciones de YouTube, así que es
  solo para uso personal, no para publicar en Google Play.

**Si YouTube cambia algo y deja de funcionar:** casi siempre se arregla
subiendo la versión de `youtube_explode_dart`. Dependabot
(`.github/dependabot.yml`) lo revisa a diario y abre un PR solo; al hacer
*Squash and merge* se compila un APK nuevo en *Releases*. A mano:
`flutter pub upgrade youtube_explode_dart`.

En **Huawei/EMUI**, si la música se corta con la pantalla apagada: Ajustes >
Batería > Inicio de aplicaciones > Music App > *Gestionar manualmente* y
activar las tres opciones.

## Web: límites de la API de YouTube

En la web el navegador no permite leer YouTube directamente, así que allí se
usa la YouTube Data API y el reproductor oficial:

- El reproductor de YouTube debe estar visible: no hay audio en segundo plano
  ni descargas.
- Cuota gratis: 10,000 unidades al día; una búsqueda cuesta 100.
- En Windows y Linux todavía no hay reproductor: la app abre, pero muestra un
  aviso en lugar del video.

## Notificaciones push (Firebase + Supabase)

Todo sigue en Supabase; Firebase solo entrega los avisos al celular.

1. `android/app/google-services.json` (proyecto de Firebase, paquete
   `com.musicapp.music_app`). Sin ese archivo la app compila igual, sin avisos.
2. En Supabase > SQL Editor, correr
   `supabase/migrations/20261216000000_notifications.sql`.
3. Edge Functions > Deploy a new function > Via Editor: nombre `send-push`,
   pegar `supabase/functions/send-push/index.ts`. En sus ajustes, apagar
   "Verify JWT" (la protege `PUSH_WEBHOOK_SECRET`).
4. Edge Functions > Secrets: `FIREBASE_SERVICE_ACCOUNT` (el .json completo de
   la cuenta de servicio de Firebase) y `PUSH_WEBHOOK_SECRET` (una clave
   inventada).
5. Database > Webhooks > Create: tabla `notifications`, evento Insert, tipo
   "Supabase Edge Functions" → `send-push`, con el encabezado
   `x-webhook-secret` = la misma clave.

## Pruebas

```bash
flutter analyze
flutter test
```
