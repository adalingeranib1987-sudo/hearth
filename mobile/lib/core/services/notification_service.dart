import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Top-level background handler required by Firebase Messaging.
@pragma('vm:entry-point')
Future<void> hearthBackgroundMessageHandler(RemoteMessage message) async {
  // Never log message bodies or tokens.
  debugPrint('[Hearth] Background push received (id=${message.messageId ?? 'n/a'}).');
}

/// Real Firebase Cloud Messaging guard that initializes safely only when
/// `FIREBASE_ENABLED=true` and native Firebase config files are present.
class NotificationService {
  NotificationService._();

  static bool _firebaseReady = false;
  static StreamSubscription<String>? _tokenSub;
  static StreamSubscription<RemoteMessage>? _foregroundSub;

  static bool get isFirebaseReady => _firebaseReady;

  static Future<bool> initialize(AppConfig config) async {
    if (_firebaseReady) return true;
    if (!config.firebaseEnabled) {
      debugPrint(
        '[Hearth] FCM push disabled (FIREBASE_ENABLED=false). In-app inbox remains active.',
      );
      return false;
    }

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(hearthBackgroundMessageHandler);
      _firebaseReady = true;
      return true;
    } catch (error) {
      debugPrint('[Hearth] Firebase initialization skipped: $error');
      return false;
    }
  }

  /// Requests OS notification permission and registers the FCM device token in
  /// Supabase `push_tokens` for the signed-in user.
  static Future<String?> requestPermissionAndRegisterToken({
    required SupabaseClient? supabase,
    required String? userId,
    void Function(RemoteMessage message)? onForegroundMessage,
  }) async {
    if (!_firebaseReady) return null;

    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final authorized =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!authorized) return null;

      await _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((message) {
        if (onForegroundMessage != null) {
          onForegroundMessage(message);
        }
      });

      await _tokenSub?.cancel();
      _tokenSub = messaging.onRegistered.listen((newToken) async {
        if (supabase != null && userId != null) {
          await _persistToken(
            supabase: supabase,
            userId: userId,
            token: newToken,
          );
        }
      });

      await messaging.register();
      return null;
    } catch (error) {
      debugPrint('[Hearth] FCM permission/token error: $error');
      return null;
    }
  }

  static Future<void> _persistToken({
    required SupabaseClient supabase,
    required String userId,
    required String token,
  }) async {
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => kIsWeb ? 'web' : null,
    };
    if (platform == null) return;
    try {
      await supabase.from('push_tokens').upsert(
        {
          'user_id': userId,
          'token': token,
          'platform': platform,
          'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'token',
      );
    } catch (error) {
      // Never print the FCM token itself.
      debugPrint('[Hearth] Failed to register push token: $error');
    }
  }

  static Future<void> dispose() async {
    await _tokenSub?.cancel();
    await _foregroundSub?.cancel();
    _tokenSub = null;
    _foregroundSub = null;
  }
}
