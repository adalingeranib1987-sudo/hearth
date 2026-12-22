# Hearth Mobile (Flutter — Android & iOS)

Shared Flutter 3.50 / Dart 3.14 mobile application for **Hearth**, strictly following `/home/antigravity/hearth/docs/01-PRD.md` through `05-UI-DESIGN-SYSTEM.md`.

## Run & Build Configuration

Hearth never hardcodes secrets or simulates a backend. Supply public client configuration via `--dart-define`:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<supabase-publishable-or-anon-key> \
  --dart-define=LIVEKIT_URL=wss://<project>.livekit.cloud \
  --dart-define=FIREBASE_ENABLED=false
```

When `SUPABASE_URL` / `SUPABASE_ANON_KEY` are omitted, the app boots honestly into the editorial Welcome & Setup preview with a clear configuration banner (`SetupGuideScreen`) rather than crashing or faking backend responses.

## Architecture

- `lib/core/config/` — typed `AppConfig` (`--dart-define` loader + redacted summary)
- `lib/core/theme/` — Material 3 light & dark themes matching `docs/05-UI-DESIGN-SYSTEM.md` + persisted `ThemeModeController`
- `lib/core/network/` — typed `ApiClient` with Bearer JWT injection & structured error envelope parsing
- `lib/core/models/` — immutable domain models matching `docs/03-DATABASE-SCHEMA.md`
- `lib/core/services/` — `SupabaseService`, `NotificationService` (Firebase Cloud Messaging), `PermissionService`, `HearthRepository`
- `lib/core/router/` — `go_router` navigation shell with suspended-account & onboarding guards
- `lib/core/widgets/` — `HearthButton`, `EmptyStateView`, `ErrorStateView`, `LoadingSkeletonList`, `ConfigNoticeBanner`, `CommunityCard`, `ReportSheet`
- `lib/features/` — `auth`, `onboarding`, `discover`, `communities`, `rooms` (pre-join lobby defaulting mic/cam OFF + live `livekit_client` room), `inbox`, `guidelines`, `settings`

## Platform Notes

- **Android:** `AndroidManifest.xml` declares `INTERNET`, `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_NETWORK_STATE`, `BLUETOOTH` (`maxSdkVersion="30"`), `BLUETOOTH_CONNECT`, `POST_NOTIFICATIONS`; `minSdk = 24`; label `Hearth`.
- **iOS:** `Info.plist` declares `NSCameraUsageDescription`, `NSMicrophoneUsageDescription`, `NSBluetoothAlwaysUsageDescription`, `UIBackgroundModes` (`audio`, `fetch`, `remote-notification`), and display name `Hearth`. Native iOS compilation/signing requires macOS and Xcode.

## Verification

```bash
flutter analyze
flutter test
flutter build apk --debug
```
