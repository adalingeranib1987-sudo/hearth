import 'package:material_ui/material_ui.dart';

import '../theme/hearth_theme.dart';

enum HearthButtonVariant { primary, secondary, ghost, danger }

/// Reusable accessible button matching `docs/05-UI-DESIGN-SYSTEM.md`.
/// Enforces a minimum 48dp touch target, loading spinner, and disabled states.
class HearthButton extends StatelessWidget {
  const HearthButton({
    required this.label,
    required this.onPressed,
    this.variant = HearthButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expanded = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final HearthButtonVariant variant;
  final IconData? icon;
  final bool loading;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final effectiveOnPressed = loading ? null : onPressed;

    final child = loading
        ? SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                variant == HearthButtonVariant.primary ||
                        variant == HearthButtonVariant.danger
                    ? Theme.of(context).colorScheme.onPrimary
                    : c.accentPrimary,
              ),
            ),
          )
        : Row(
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: HearthSpacing.xs),
              ],
              Flexible(
                child: Text(label, overflow: TextOverflow.ellipsis),
              ),
            ],
          );

    final Widget button = switch (variant) {
      HearthButtonVariant.primary => FilledButton(
          onPressed: effectiveOnPressed,
          child: child,
        ),
      HearthButtonVariant.danger => FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: c.statusDanger,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          child: child,
        ),
      HearthButtonVariant.secondary => OutlinedButton(
          onPressed: effectiveOnPressed,
          child: child,
        ),
      HearthButtonVariant.ghost => TextButton(
          onPressed: effectiveOnPressed,
          child: child,
        ),
    };

    return Semantics(
      button: true,
      enabled: effectiveOnPressed != null,
      label: label,
      child: expanded ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}
