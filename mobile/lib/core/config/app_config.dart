/// Runtime configuration injected strictly via `--dart-define`.
///
/// Hearth NEVER embeds service-role keys, LiveKit API secrets, or hardcoded
/// credentials in client bundles. Only public client endpoints and the Supabase
/// anonymous key are accepted here.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.livekitUrl,
    required this.apiBaseUrl,
    required this.firebaseEnabled,
    required this.environment,
  });

  /// Loads configuration from compile-time `--dart-define` values.
  factory AppConfig.fromEnvironment() {
    const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    const livekitUrl = String.fromEnvironment('LIVEKIT_URL');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const firebaseEnabled = bool.fromEnvironment('FIREBASE_ENABLED');
    const environment = String.fromEnvironment(
      'APP_ENV',
      defaultValue: 'development',
    );

    return AppConfig(
      supabaseUrl: supabaseUrl.trim(),
      supabaseAnonKey: supabaseAnonKey.trim(),
      livekitUrl: livekitUrl.trim(),
      apiBaseUrl: apiBaseUrl.trim(),
      firebaseEnabled: firebaseEnabled,
      environment: environment.trim().isEmpty
          ? 'development'
          : environment.trim(),
    );
  }

  /// Safe unconfigured fallback used in tests or when no defines are passed.
  static const AppConfig empty = AppConfig(
    supabaseUrl: '',
    supabaseAnonKey: '',
    livekitUrl: '',
    apiBaseUrl: '',
    firebaseEnabled: false,
    environment: 'development',
  );

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String livekitUrl;
  final String apiBaseUrl;
  final bool firebaseEnabled;
  final String environment;

  /// Whether a valid Supabase HTTP(S) URL and anonymous key were supplied.
  bool get isSupabaseConfigured {
    if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) return false;
    final uri = Uri.tryParse(supabaseUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return uri.scheme == 'https' || uri.scheme == 'http';
  }

  /// Whether a LiveKit WebSocket URL was supplied.
  /// Note: actual room tokens always come from the server `livekit-token` endpoint.
  bool get isLivekitConfigured {
    if (livekitUrl.isEmpty) return false;
    final uri = Uri.tryParse(livekitUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return uri.scheme == 'wss' || uri.scheme == 'ws';
  }

  /// Base URL for privileged Edge Functions (`livekit-token`, `room-control`, etc.).
  String get functionsBaseUrl {
    if (apiBaseUrl.isNotEmpty) {
      return apiBaseUrl.endsWith('/')
          ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
          : apiBaseUrl;
    }
    if (!isSupabaseConfigured) return '';
    final normalized = supabaseUrl.endsWith('/')
        ? supabaseUrl.substring(0, supabaseUrl.length - 1)
        : supabaseUrl;
    return '$normalized/functions/v1';
  }

  /// List of missing required configuration keys for honest user/dev guidance.
  List<String> get missingKeys {
    final missing = <String>[];
    if (supabaseUrl.isEmpty) missing.add('SUPABASE_URL');
    if (supabaseAnonKey.isEmpty) missing.add('SUPABASE_ANON_KEY');
    return missing;
  }

  /// Optional integration keys that are not yet configured.
  List<String> get optionalMissingKeys {
    final missing = <String>[];
    if (!isLivekitConfigured) missing.add('LIVEKIT_URL');
    if (!firebaseEnabled) missing.add('FIREBASE_ENABLED');
    return missing;
  }

  /// Redacted diagnostic map safe for display or privacy-aware logs.
  Map<String, String> toRedactedSummary() {
    return {
      'environment': environment,
      'SUPABASE_URL': _redactUrl(supabaseUrl),
      'SUPABASE_ANON_KEY': _redactSecret(supabaseAnonKey),
      'LIVEKIT_URL': _redactUrl(livekitUrl),
      'API_BASE_URL': _redactUrl(apiBaseUrl),
      'FIREBASE_ENABLED': firebaseEnabled.toString(),
    };
  }

  static String _redactUrl(String raw) {
    if (raw.isEmpty) return 'not configured';
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return 'invalid url';
    return '${uri.scheme}://${uri.host}';
  }

  static String _redactSecret(String raw) {
    if (raw.isEmpty) return 'not configured';
    if (raw.length <= 8) return '••••••••';
    return '${raw.substring(0, 4)}…${raw.substring(raw.length - 4)}';
  }
}
