import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';

/// Polished editorial welcome screen using Hearth's staged cover imagery.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final PageController _pageController = PageController(viewportFraction: 0.9);
  int _activePage = 0;

  static const _slides = [
    _EditorialSlide(
      imageAsset: 'assets/images/salon.jpg',
      tag: 'Moderated Salons',
      title: 'Thoughtful rooms, never random roulette.',
      caption:
          'Every live video discussion belongs to a curated community with clear house rules and active hosts.',
    ),
    _EditorialSlide(
      imageAsset: 'assets/images/books.jpg',
      tag: 'Shared Interests',
      title: 'Gather around what you love reading and making.',
      caption:
          'Discover circles by language and topic, join calm text threads, and RSVP to scheduled rooms.',
    ),
    _EditorialSlide(
      imageAsset: 'assets/images/trails.jpg',
      tag: 'Consent First',
      title: 'Your mic, camera, and connections stay yours.',
      caption:
          'Pre-join lobbies always start muted and camera-off. Direct connections require explicit invitation acceptance.',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  HearthSpacing.lg,
                  HearthSpacing.md,
                  HearthSpacing.lg,
                  HearthSpacing.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.accentPrimary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.local_fire_department_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: HearthSpacing.sm),
                    Text(
                      'Hearth',
                      style: context.textTheme.titleLarge?.copyWith(
                        letterSpacing: -0.4,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Community guidelines',
                      icon: const Icon(Icons.shield_outlined),
                      onPressed: () => context.push('/guidelines'),
                    ),
                  ],
                ),
              ),
            ),
            if (!config.isSupabaseConfigured)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearthSpacing.lg,
                    vertical: HearthSpacing.xs,
                  ),
                  child: ConfigNoticeBanner(
                    config: config,
                    onSetupTap: () => context.push('/setup'),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 360,
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (index) => setState(() => _activePage = index),
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: HearthSpacing.sm,
                      ),
                      child: _SlideCard(slide: slide),
                    );
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_slides.length, (i) {
                  final active = i == _activePage;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: active ? c.accentPrimary : c.borderStrong,
                      borderRadius: BorderRadius.circular(HearthRadius.pill),
                    ),
                  );
                }),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(HearthSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _slides[_activePage].title,
                      style: context.textTheme.displaySmall?.copyWith(
                        fontSize: 28,
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    Text(
                      _slides[_activePage].caption,
                      style: context.textTheme.bodyLarge?.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.xl),
                    HearthButton(
                      label: config.isSupabaseConfigured
                          ? 'Create an account'
                          : 'Preview sign up',
                      expanded: true,
                      onPressed: () => context.push('/sign-up'),
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    HearthButton(
                      label: 'Sign in',
                      variant: HearthButtonVariant.secondary,
                      expanded: true,
                      onPressed: () => context.push('/sign-in'),
                    ),
                    const SizedBox(height: HearthSpacing.xs),
                    Center(
                      child: TextButton(
                        onPressed: () => context.go('/discover'),
                        child: Text(
                          config.isSupabaseConfigured
                              ? 'Browse public communities'
                              : 'Preview Discovery & Lobby',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorialSlide {
  const _EditorialSlide({
    required this.imageAsset,
    required this.tag,
    required this.title,
    required this.caption,
  });

  final String imageAsset;
  final String tag;
  final String title;
  final String caption;
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({required this.slide});

  final _EditorialSlide slide;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(HearthRadius.modal),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            slide.imageAsset,
            fit: BoxFit.cover,
            semanticLabel: slide.tag,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.45),
                ],
              ),
            ),
          ),
          Positioned(
            left: HearthSpacing.md,
            bottom: HearthSpacing.md,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: c.bgSurface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(HearthRadius.pill),
              ),
              child: Text(
                slide.tag,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
