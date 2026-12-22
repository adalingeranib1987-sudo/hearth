import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/auth/forgot_password_screen.dart';
import '../../features/auth/setup_guide_screen.dart';
import '../../features/auth/sign_in_screen.dart';
import '../../features/auth/sign_up_screen.dart';
import '../../features/auth/suspended_gate_screen.dart';
import '../../features/auth/welcome_screen.dart';
import '../../features/communities/community_detail_screen.dart';
import '../../features/communities/create_community_screen.dart';
import '../../features/communities/my_communities_screen.dart';
import '../../features/discover/discover_screen.dart';
import '../../features/guidelines/guidelines_screen.dart';
import '../../features/inbox/inbox_screen.dart';
import '../../features/lounge/lounge_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/rooms/room_lobby_screen.dart';
import '../../features/settings/account_management_screen.dart';
import '../../features/settings/blocked_users_screen.dart';
import '../../features/settings/edit_profile_screen.dart';
import '../../features/settings/privacy_settings_screen.dart';
import '../../features/settings/profile_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authControllerProvider);

  return GoRouter(
    initialLocation: auth.status == AuthStatus.authenticated
        ? (auth.needsOnboarding ? '/onboarding' : '/discover')
        : '/welcome',
    redirect: (context, state) {
      final loc = state.matchedLocation;

      if (auth.status == AuthStatus.suspended &&
          loc != '/suspended' &&
          loc != '/guidelines') {
        return '/suspended';
      }

      if (auth.status == AuthStatus.authenticated &&
          auth.needsOnboarding &&
          loc != '/onboarding' &&
          loc != '/guidelines') {
        return '/onboarding';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        builder: (_, _) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (_, _) => const SignInScreen(),
      ),
      GoRoute(
        path: '/sign-up',
        builder: (_, _) => const SignUpScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/suspended',
        builder: (_, _) => const SuspendedGateScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/setup',
        builder: (_, _) => const SetupGuideScreen(),
      ),
      GoRoute(
        path: '/guidelines',
        builder: (_, _) => const GuidelinesScreen(),
      ),
      GoRoute(
        path: '/lounge',
        builder: (_, _) => const LoungeScreen(),
      ),
      GoRoute(
        path: '/communities/new',
        builder: (_, _) => const CreateCommunityScreen(),
      ),
      GoRoute(
        path: '/communities/:id',
        builder: (_, state) => CommunityDetailScreen(
          communityId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/rooms/:id/lobby',
        builder: (_, state) => RoomLobbyScreen(
          roomId: state.pathParameters['id'] ?? 'preview',
          roomTitle:
              state.uri.queryParameters['title'] ?? 'Community Video Room',
        ),
      ),
      GoRoute(
        path: '/settings/profile',
        builder: (_, _) => const EditProfileScreen(),
      ),
      GoRoute(
        path: '/settings/privacy',
        builder: (_, _) => const PrivacySettingsScreen(),
      ),
      GoRoute(
        path: '/settings/blocked',
        builder: (_, _) => const BlockedUsersScreen(),
      ),
      GoRoute(
        path: '/settings/account',
        builder: (_, _) => const AccountManagementScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _HearthShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/discover',
                builder: (_, _) => const DiscoverScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/communities',
                builder: (_, _) => const MyCommunitiesScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/inbox',
                builder: (_, _) => const InboxScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class _HearthShellScaffold extends StatelessWidget {
  const _HearthShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: 'Discover',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups_rounded),
            label: 'Communities',
          ),
          NavigationDestination(
            icon: Icon(Icons.inbox_outlined),
            selectedIcon: Icon(Icons.inbox_rounded),
            label: 'Inbox',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
