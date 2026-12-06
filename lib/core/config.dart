/// Claves de configuración que se pasan al compilar con --dart-define
/// (ver README). Nunca se guardan en el código.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const youtubeApiKey = String.fromEnvironment('YOUTUBE_API_KEY');

  /// País por defecto para los rankings (código ISO 3166-1).
  static const defaultRegion = String.fromEnvironment(
    'DEFAULT_REGION',
    defaultValue: 'PE',
  );

  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
  static bool get hasYoutube => youtubeApiKey.isNotEmpty;
}
