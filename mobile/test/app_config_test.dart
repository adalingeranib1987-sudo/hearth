import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/core/config/app_config.dart';

void main() {
  group('AppConfig', () {
    test('empty config reports unconfigured and lists missing required keys', () {
      const config = AppConfig.empty;

      expect(config.isSupabaseConfigured, isFalse);
      expect(config.isLivekitConfigured, isFalse);
      expect(config.functionsBaseUrl, isEmpty);
      expect(config.missingKeys, ['SUPABASE_URL', 'SUPABASE_ANON_KEY']);
      expect(config.optionalMissingKeys, ['LIVEKIT_URL', 'FIREBASE_ENABLED']);
    });

    test('valid Supabase and LiveKit URLs report configured', () {
      const config = AppConfig(
        supabaseUrl: 'https://hearthdemo.supabase.co/',
        supabaseAnonKey: 'anon_1234567890abcdef',
        livekitUrl: 'wss://hearth.livekit.cloud',
        apiBaseUrl: '',
        firebaseEnabled: true,
        environment: 'staging',
      );

      expect(config.isSupabaseConfigured, isTrue);
      expect(config.isLivekitConfigured, isTrue);
      expect(config.functionsBaseUrl, 'https://hearthdemo.supabase.co/functions/v1');
      expect(config.missingKeys, isEmpty);
      expect(config.optionalMissingKeys, isEmpty);
    });

    test('invalid schemes are rejected safely', () {
      const bad = AppConfig(
        supabaseUrl: 'ftp://example.com',
        supabaseAnonKey: 'key123456789',
        livekitUrl: 'https://not-a-ws.example.com',
        apiBaseUrl: '',
        firebaseEnabled: false,
        environment: 'test',
      );

      expect(bad.isSupabaseConfigured, isFalse);
      expect(bad.isLivekitConfigured, isFalse);
    });

    test('toRedactedSummary redacts keys and preserves host only', () {
      const config = AppConfig(
        supabaseUrl: 'https://hearth.supabase.co/path?secret=1',
        supabaseAnonKey: 'abcd12345678wxyz',
        livekitUrl: 'wss://room.livekit.cloud/rtc',
        apiBaseUrl: '',
        firebaseEnabled: false,
        environment: 'production',
      );

      final summary = config.toRedactedSummary();
      expect(summary['SUPABASE_URL'], 'https://hearth.supabase.co');
      expect(summary['SUPABASE_ANON_KEY'], 'abcd…wxyz');
      expect(summary['SUPABASE_ANON_KEY'], isNot(contains('12345678')));
      expect(summary['LIVEKIT_URL'], 'wss://room.livekit.cloud');
      expect(summary['API_BASE_URL'], 'not configured');
    });

    test('custom API_BASE_URL overrides derived Edge Function URL', () {
      const config = AppConfig(
        supabaseUrl: 'https://hearth.supabase.co',
        supabaseAnonKey: 'anon_key_12345',
        livekitUrl: '',
        apiBaseUrl: 'https://api.hearth.app/v1/',
        firebaseEnabled: false,
        environment: 'production',
      );

      expect(config.functionsBaseUrl, 'https://api.hearth.app/v1');
    });
  });
}
