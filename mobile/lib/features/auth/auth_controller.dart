import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/supabase_service.dart';

enum AuthStatus {
  unconfigured,
  unauthenticated,
  authenticated,
  suspended,
}

class HearthAuthState {
  const HearthAuthState({
    required this.status,
    this.profile,
    this.email,
    this.loading = false,
    this.error,
  });

  final AuthStatus status;
  final UserProfile? profile;
  final String? email;
  final bool loading;
  final String? error;

  bool get needsOnboarding =>
      status == AuthStatus.authenticated &&
      profile != null &&
      !profile!.onboardingCompleted;

  HearthAuthState copyWith({
    AuthStatus? status,
    UserProfile? profile,
    String? email,
    bool? loading,
    String? error,
    bool clearError = false,
    bool clearProfile = false,
  }) {
    return HearthAuthState(
      status: status ?? this.status,
      profile: clearProfile ? null : (profile ?? this.profile),
      email: email ?? this.email,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthController extends Notifier<HearthAuthState> {
  StreamSubscription<AuthState>? _authSub;

  @override
  HearthAuthState build() {
    final config = ref.watch(appConfigProvider);
    final client = SupabaseService.clientOrNull;

    if (!config.isSupabaseConfigured || client == null) {
      return const HearthAuthState(status: AuthStatus.unconfigured);
    }

    _authSub?.cancel();
    _authSub = client.auth.onAuthStateChange.listen((data) {
      if (!ref.mounted) return;
      final session = data.session;
      if (session == null) {
        state = const HearthAuthState(status: AuthStatus.unauthenticated);
      } else {
        unawaited(_loadProfile(session.user));
      }
    });

    ref.onDispose(() {
      _authSub?.cancel();
      _authSub = null;
    });

    final currentUser = client.auth.currentUser;
    if (currentUser != null) {
      unawaited(_loadProfile(currentUser));
      return HearthAuthState(
        status: AuthStatus.authenticated,
        email: currentUser.email,
        loading: true,
      );
    }

    return const HearthAuthState(status: AuthStatus.unauthenticated);
  }

  Future<void> _loadProfile(User user) async {
    try {
      final repo = ref.read(hearthRepositoryProvider);
      final profile = await repo.fetchMyProfile();
      if (!ref.mounted) return;

      if (profile != null && profile.isCurrentlySuspended) {
        state = HearthAuthState(
          status: AuthStatus.suspended,
          profile: profile,
          email: user.email,
        );
        return;
      }

      state = HearthAuthState(
        status: AuthStatus.authenticated,
        profile: profile,
        email: user.email,
      );

      unawaited(
        NotificationService.requestPermissionAndRegisterToken(
          supabase: SupabaseService.clientOrNull,
          userId: user.id,
        ),
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = HearthAuthState(
        status: AuthStatus.authenticated,
        email: user.email,
        error: 'Unable to load profile details. Please retry.',
      );
    }
  }

  Future<void> refreshProfile() async {
    final user = SupabaseService.clientOrNull?.auth.currentUser;
    if (user == null) return;
    await _loadProfile(user);
  }

  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    final client = SupabaseService.clientOrNull;
    if (client == null) {
      return 'Supabase is not configured. Provide credentials via --dart-define.';
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (response.user != null) {
        await _loadProfile(response.user!);
      }
      return null;
    } on AuthException catch (e) {
      state = state.copyWith(loading: false, error: e.message);
      return e.message;
    } catch (_) {
      const msg = 'Unable to sign in right now. Please check your connection.';
      state = state.copyWith(loading: false, error: msg);
      return msg;
    }
  }

  Future<({String? error, bool needsEmailConfirmation})> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final client = SupabaseService.clientOrNull;
    if (client == null) {
      return (
        error:
            'Supabase is not configured. Provide credentials via --dart-define.',
        needsEmailConfirmation: false,
      );
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final response = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'display_name': displayName.trim()},
      );
      state = state.copyWith(loading: false);
      if (response.session == null) {
        return (error: null, needsEmailConfirmation: true);
      }
      if (response.user != null) {
        await _loadProfile(response.user!);
      }
      return (error: null, needsEmailConfirmation: false);
    } on AuthException catch (e) {
      state = state.copyWith(loading: false, error: e.message);
      return (error: e.message, needsEmailConfirmation: false);
    } catch (_) {
      const msg = 'Unable to create your account right now.';
      state = state.copyWith(loading: false, error: msg);
      return (error: msg, needsEmailConfirmation: false);
    }
  }

  Future<String?> signInWithGoogle() async {
    final client = SupabaseService.clientOrNull;
    if (client == null) {
      return 'Supabase is not configured. Provide credentials via --dart-define.';
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final launched = await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : 'app.hearth://login-callback',
        authScreenLaunchMode: LaunchMode.externalApplication,
        queryParams: const {'prompt': 'select_account'},
      );
      if (!launched) {
        const msg = 'Could not open Google sign-in. Please try again.';
        state = state.copyWith(loading: false, error: msg);
        return msg;
      }
      state = state.copyWith(loading: false);
      return null;
    } on AuthException catch (e) {
      state = state.copyWith(loading: false, error: e.message);
      return e.message;
    } catch (_) {
      const msg = 'Unable to start Google sign-in right now.';
      state = state.copyWith(loading: false, error: msg);
      return msg;
    }
  }

  Future<String?> sendPasswordReset(String email) async {
    final client = SupabaseService.clientOrNull;
    if (client == null) {
      return 'Supabase is not configured. Provide credentials via --dart-define.';
    }
    try {
      await client.auth.resetPasswordForEmail(email.trim());
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Unable to send reset email right now.';
    }
  }

  Future<void> signOut({bool globalScope = false}) async {
    final client = SupabaseService.clientOrNull;
    if (client == null) return;
    await client.auth.signOut(
      scope: globalScope ? SignOutScope.global : SignOutScope.local,
    );
    if (ref.mounted) {
      state = const HearthAuthState(status: AuthStatus.unauthenticated);
    }
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, HearthAuthState>(AuthController.new);
