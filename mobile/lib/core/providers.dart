import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'network/api_client.dart';
import 'services/hearth_repository.dart';
import 'services/permission_service.dart';
import 'services/supabase_service.dart';

final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});

final permissionServiceProvider = Provider<PermissionService>((ref) {
  return const PermissionService();
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(appConfigProvider);
  return ApiClient(
    baseUrl: config.functionsBaseUrl,
    anonKey: config.supabaseAnonKey,
    tokenProvider: () async {
      final client = SupabaseService.clientOrNull;
      return client?.auth.currentSession?.accessToken;
    },
  );
});

final hearthRepositoryProvider = Provider<HearthRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  final apiClient = ref.watch(apiClientProvider);
  return HearthRepository(
    config: config,
    apiClient: apiClient,
  );
});
