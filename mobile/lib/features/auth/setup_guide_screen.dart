import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';

/// Transparent developer/operator checklist when `--dart-define` values are absent.
class SetupGuideScreen extends ConsumerWidget {
  const SetupGuideScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final summary = config.toRedactedSummary();
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Environment Setup')),
      body: ListView(
        padding: const EdgeInsets.all(HearthSpacing.lg),
        children: [
          Text(
            'Runtime Configuration',
            style: context.textTheme.headlineSmall,
          ),
          const SizedBox(height: HearthSpacing.xs),
          Text(
            'Hearth never hardcodes secrets or simulates a backend. Supply public client configuration via --dart-define when running or building:',
            style: context.textTheme.bodyMedium,
          ),
          const SizedBox(height: HearthSpacing.md),
          Container(
            padding: const EdgeInsets.all(HearthSpacing.md),
            decoration: BoxDecoration(
              color: c.bgSubtle,
              borderRadius: BorderRadius.circular(HearthRadius.card),
              border: Border.all(color: c.borderHairline),
            ),
            child: const SelectableText(
              'flutter run \\\n'
              '  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \\\n'
              '  --dart-define=SUPABASE_ANON_KEY=<anon-key> \\\n'
              '  --dart-define=LIVEKIT_URL=wss://<project>.livekit.cloud \\\n'
              '  --dart-define=FIREBASE_ENABLED=false',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: HearthSpacing.lg),
          Text(
            'Current Redacted Status',
            style: context.textTheme.titleMedium,
          ),
          const SizedBox(height: HearthSpacing.sm),
          Card(
            child: Column(
              children: summary.entries.map((entry) {
                final configured = entry.value != 'not configured' &&
                    entry.value != 'invalid url' &&
                    entry.value != 'false';
                return ListTile(
                  title: Text(
                    entry.key,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(entry.value),
                  trailing: Icon(
                    configured
                        ? Icons.check_circle_outline_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: configured ? c.statusLive : c.textTertiary,
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
