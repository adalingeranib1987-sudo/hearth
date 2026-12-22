import 'package:material_ui/material_ui.dart';

import '../theme/hearth_theme.dart';
import 'hearth_button.dart';

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: c.bgSubtle,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.borderHairline),
                ),
                child: Icon(icon, color: c.textSecondary, size: 26),
              ),
              const SizedBox(height: HearthSpacing.md),
              Text(
                title,
                style: context.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                message,
                style: context.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: HearthSpacing.lg),
                HearthButton(label: actionLabel!, onPressed: onAction),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    required this.title,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Try again',
    super.key,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: c.statusDangerSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.error_outline_rounded,
                  color: c.statusDanger,
                  size: 28,
                ),
              ),
              const SizedBox(height: HearthSpacing.md),
              Text(
                title,
                style: context.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                message,
                style: context.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: HearthSpacing.lg),
                HearthButton(
                  label: retryLabel,
                  variant: HearthButtonVariant.secondary,
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm loading skeleton honoring `MediaQuery.disableAnimations`.
class LoadingSkeletonList extends StatelessWidget {
  const LoadingSkeletonList({this.itemCount = 4, super.key});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    return ListView.separated(
      padding: const EdgeInsets.all(HearthSpacing.md),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: HearthSpacing.sm),
      itemBuilder: (context, index) {
        return Container(
          padding: const EdgeInsets.all(HearthSpacing.md),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(HearthRadius.card),
            border: Border.all(color: c.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SkeletonBar(width: 180, height: 16, color: c.bgSubtle),
              const SizedBox(height: HearthSpacing.xs),
              _SkeletonBar(
                width: double.infinity,
                height: 12,
                color: c.bgSubtle,
              ),
              const SizedBox(height: 6),
              _SkeletonBar(width: 220, height: 12, color: c.bgSubtle),
            ],
          ),
        );
      },
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.width,
    required this.height,
    required this.color,
  });

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      excludeSemantics: true,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(HearthRadius.pill),
        ),
      ),
    );
  }
}
