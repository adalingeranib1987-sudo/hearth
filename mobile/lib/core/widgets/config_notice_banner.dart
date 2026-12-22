import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/hearth_theme.dart';

/// Honest banner displayed when Supabase / LiveKit configuration has not been
/// supplied via `--dart-define`. Never pretends a backend is connected.
class ConfigNoticeBanner extends StatelessWidget {
  const ConfigNoticeBanner({
    required this.config,
    this.onSetupTap,
    super.key,
  });

  final AppConfig config;
  final VoidCallback? onSetupTap;

  @override
  Widget build(BuildContext context) {
    if (config.isSupabaseConfigured) return const SizedBox.shrink();
    final c = context.hearthColors;
    final missing = config.missingKeys.join(', ');

    return Semantics(
      container: true,
      label: 'Backend configuration required: $missing',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(HearthSpacing.md),
        decoration: BoxDecoration(
          color: c.statusWarnSoft,
          borderRadius: BorderRadius.circular(HearthRadius.card),
          border: Border.all(color: c.statusWarn.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: c.statusWarn, size: 20),
            const SizedBox(width: HearthSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Backend not configured',
                    style: context.textTheme.titleSmall?.copyWith(
                      color: c.statusWarn,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Missing $missing. Pass values with --dart-define to connect live accounts, chat, and moderated video rooms.',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  if (onSetupTap != null) ...[
                    const SizedBox(height: HearthSpacing.xs),
                    TextButton(
                      onPressed: onSetupTap,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HearthSpacing.xs,
                        ),
                        minimumSize: const Size(48, 36),
                        foregroundColor: c.statusWarn,
                      ),
                      child: const Text('View setup instructions'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
