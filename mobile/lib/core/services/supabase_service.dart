import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Safe initialization guard around `supabase_flutter`.
///
/// When `SUPABASE_URL` or `SUPABASE_ANON_KEY` are absent from `--dart-define`,
/// initialization is skipped cleanly so the app boots into the honest
/// unconfigured setup experience without crashing or faking backend state.
class SupabaseService {
  SupabaseService._();

  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  static SupabaseClient? get clientOrNull =>
      _initialized ? Supabase.instance.client : null;

  static Future<bool> initialize(AppConfig config) async {
    if (_initialized) return true;
    if (!config.isSupabaseConfigured) {
      debugPrint(
        '[Hearth] Supabase not configured (missing: ${config.missingKeys.join(', ')}). Booting in setup preview mode.',
      );
      return false;
    }

    try {
      await Supabase.initialize(
        url: config.supabaseUrl,
        publishableKey: config.supabaseAnonKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      _initialized = true;
      return true;
    } catch (error) {
      debugPrint('[Hearth] Supabase initialization failed: $error');
      return false;
    }
  }
}
