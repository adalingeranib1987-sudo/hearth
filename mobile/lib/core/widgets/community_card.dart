import 'package:material_ui/material_ui.dart';

import '../constants/curated_catalog.dart';
import '../models/domain_models.dart';
import '../theme/hearth_theme.dart';

/// Community discovery card following `docs/05-UI-DESIGN-SYSTEM.md`.
class CommunityCard extends StatelessWidget {
  const CommunityCard({
    required this.community,
    required this.onTap,
    this.trailingAction,
    super.key,
  });

  final Community community;
  final VoidCallback onTap;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final hasLiveRoom = community.liveRoomCount > 0;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _CoverImage(coverUrl: community.coverUrl),
                  if (hasLiveRoom)
                    Positioned(
                      top: HearthSpacing.sm,
                      left: HearthSpacing.sm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.statusLive,
                          borderRadius: BorderRadius.circular(HearthRadius.pill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${community.liveRoomCount} live',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          community.name,
                          style: context.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (community.visibility == 'request_to_join')
                        Padding(
                          padding: const EdgeInsets.only(left: HearthSpacing.xs),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: c.textTertiary,
                            semanticLabel: 'Request to join',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    community.description,
                    style: context.textTheme.bodyMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  Wrap(
                    spacing: HearthSpacing.xs,
                    runSpacing: 6,
                    children: [
                      _Pill(
                        label: CuratedCatalog.languageLabel(
                          community.primaryLanguage,
                        ),
                        background: c.bgSubtle,
                        foreground: c.textPrimary,
                      ),
                      for (final topic in community.topics.take(2))
                        _Pill(
                          label: topic,
                          background: c.accentPrimarySoft,
                          foreground: c.accentPrimary,
                        ),
                    ],
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  Row(
                    children: [
                      Icon(
                        Icons.people_outline_rounded,
                        size: 16,
                        color: c.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${community.memberCount} members',
                        style: context.textTheme.bodySmall,
                      ),
                      const Spacer(),
                      ?trailingAction,
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverImage extends StatelessWidget {
  const _CoverImage({this.coverUrl});

  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final url = coverUrl;
    if (url != null && (url.startsWith('http://') || url.startsWith('https://'))) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(c),
      );
    }
    if (url != null && url.startsWith('assets/')) {
      return Image.asset(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(c),
      );
    }
    return _fallback(c);
  }

  Widget _fallback(HearthColors c) {
    return Container(
      color: c.bgSubtle,
      child: Center(
        child: Icon(
          Icons.forum_outlined,
          size: 36,
          color: c.textTertiary,
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(HearthRadius.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}
