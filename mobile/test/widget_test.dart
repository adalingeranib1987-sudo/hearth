import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app.dart';
import 'package:hearth/core/config/app_config.dart';
import 'package:hearth/core/providers.dart';
import 'package:hearth/core/theme/hearth_theme.dart';
import 'package:hearth/features/guidelines/guidelines_screen.dart';
import 'package:hearth/features/rooms/room_lobby_screen.dart';
import 'package:hearth/features/settings/account_management_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('WelcomeScreen shows honest unconfigured banner when env absent',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig.empty),
        ],
        child: const HearthApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hearth'), findsOneWidget);
    expect(find.text('Backend not configured'), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Preview Discovery & Lobby'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Preview Discovery & Lobby'), findsOneWidget);
  });

  testWidgets('GuidelinesScreen renders platform guidelines content',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig.empty),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: const GuidelinesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Community Guidelines'), findsOneWidget);
    expect(find.text('Hearth Community Guidelines'), findsOneWidget);
    expect(find.textContaining('Consent & Respect'), findsOneWidget);
  });

  testWidgets('Pre-join RoomLobbyScreen defaults mic and camera OFF',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig.empty),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: const RoomLobbyScreen(
            roomId: 'preview',
            roomTitle: 'Evening Book Salon',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Evening Book Salon'), findsOneWidget);
    expect(find.text('Mic: OFF'), findsOneWidget);
    expect(find.text('Camera: OFF'), findsOneWidget);
    expect(find.text('Camera is off'), findsOneWidget);
    expect(find.text('Microphone muted on join'), findsOneWidget);
  });

  testWidgets('Account deletion button requires exact confirmation phrase',
      (tester) async {
    expect(isValidDeleteConfirmation('delete my account'), isFalse);
    expect(isValidDeleteConfirmation('DELETE'), isFalse);
    expect(isValidDeleteConfirmation('DELETE MY ACCOUNT'), isTrue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig.empty),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: const AccountManagementScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('delete_account_submit_button')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const Key('delete_account_confirmation_field')),
      findsOneWidget,
    );
    final buttonFinder = find.descendant(
      of: find.byKey(const Key('delete_account_submit_button')),
      matching: find.byType(FilledButton),
    );
    final button = tester.widget<FilledButton>(buttonFinder);
    expect(button.onPressed, isNull);
  });
}
