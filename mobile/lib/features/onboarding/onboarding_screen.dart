import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../auth/auth_controller.dart';

/// Guided 3-step onboarding: Languages, Topic Interests, Guidelines acceptance.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  final Set<String> _selectedLanguages = {'en'};
  final Set<String> _selectedTopicIds = {};
  bool _acceptedGuidelines = false;
  bool _loadingTopics = true;
  bool _saving = false;
  String? _error;
  List<Topic> _topics = const [];
  GuidelinesDocument _guidelines = const GuidelinesDocument(
    version: CuratedCatalog.currentGuidelinesFallbackVersion,
    title: 'Hearth Community Guidelines',
    bodyMarkdown: CuratedCatalog.platformGuidelinesFallback,
  );

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) {
      setState(() => _loadingTopics = false);
      return;
    }
    try {
      final results = await Future.wait([
        repo.fetchTopics(),
        repo.fetchCurrentGuidelines(),
        repo.fetchMyTopicIds(),
      ]);
      if (!mounted) return;
      setState(() {
        _topics = results[0] as List<Topic>;
        _guidelines = results[1] as GuidelinesDocument;
        _selectedTopicIds.addAll(results[2] as Set<String>);
        _loadingTopics = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingTopics = false;
        _error = 'Unable to load topics right now. You can retry or continue.';
      });
    }
  }

  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(hearthRepositoryProvider);
      final currentProfile = ref.read(authControllerProvider).profile;
      await repo.acceptGuidelines(_guidelines.version);
      if (_selectedTopicIds.isNotEmpty) {
        await repo.saveMyInterests(_selectedTopicIds.toList());
      }
      await repo.updateMyProfile(
        displayName: currentProfile?.displayName ?? 'Member',
        bio: currentProfile?.bio ?? '',
        languages: _selectedLanguages.toList(),
        onboardingCompleted: true,
      );
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (!mounted) return;
      context.go('/discover');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save onboarding preferences: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final canAdvance = switch (_step) {
      0 => _selectedLanguages.isNotEmpty,
      1 => _topics.isEmpty || _selectedTopicIds.length >= 3,
      _ => _acceptedGuidelines,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text('Welcome (${_step + 1}/3)'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(
              value: (_step + 1) / 3,
              backgroundColor: c.bgSubtle,
              color: c.accentPrimary,
              minHeight: 3,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(HearthSpacing.lg),
                child: switch (_step) {
                  0 => _buildLanguagesStep(context),
                  1 => _buildInterestsStep(context),
                  _ => _buildGuidelinesStep(context),
                },
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.lg),
                child: Text(
                  _error!,
                  style: TextStyle(color: c.statusDanger, fontSize: 13),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(HearthSpacing.lg),
              decoration: BoxDecoration(
                color: c.bgSurface,
                border: Border(top: BorderSide(color: c.borderHairline)),
              ),
              child: Row(
                children: [
                  if (_step > 0)
                    Expanded(
                      child: HearthButton(
                        label: 'Back',
                        variant: HearthButtonVariant.secondary,
                        onPressed: _saving
                            ? null
                            : () => setState(() => _step -= 1),
                      ),
                    ),
                  if (_step > 0) const SizedBox(width: HearthSpacing.sm),
                  Expanded(
                    child: HearthButton(
                      label: _step < 2 ? 'Continue' : 'Enter Hearth',
                      loading: _saving,
                      onPressed: canAdvance
                          ? () {
                              if (_step < 2) {
                                setState(() => _step += 1);
                              } else {
                                _finish();
                              }
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLanguagesStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Which languages do you speak?',
          style: context.textTheme.headlineSmall,
        ),
        const SizedBox(height: HearthSpacing.xs),
        Text(
          'Select one or more languages so Hearth recommends relevant communities.',
          style: context.textTheme.bodyMedium,
        ),
        const SizedBox(height: HearthSpacing.lg),
        Wrap(
          spacing: HearthSpacing.xs,
          runSpacing: HearthSpacing.xs,
          children: CuratedCatalog.languages.map((lang) {
            final selected = _selectedLanguages.contains(lang.code);
            return FilterChip(
              label: Text('${lang.label} (${lang.nativeLabel})'),
              selected: selected,
              onSelected: (value) {
                setState(() {
                  if (value) {
                    _selectedLanguages.add(lang.code);
                  } else if (_selectedLanguages.length > 1) {
                    _selectedLanguages.remove(lang.code);
                  }
                });
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildInterestsStep(BuildContext context) {
    if (_loadingTopics) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pick at least 3 topics',
          style: context.textTheme.headlineSmall,
        ),
        const SizedBox(height: HearthSpacing.xs),
        Text(
          'Selected: ${_selectedTopicIds.length} (minimum 3 when catalog is available).',
          style: context.textTheme.bodyMedium,
        ),
        const SizedBox(height: HearthSpacing.lg),
        if (_topics.isEmpty)
          Text(
            'No curated topics returned yet. You can continue and update your interests later in Profile.',
            style: context.textTheme.bodyLarge,
          )
        else
          Wrap(
            spacing: HearthSpacing.xs,
            runSpacing: HearthSpacing.xs,
            children: _topics.map((topic) {
              final selected = _selectedTopicIds.contains(topic.id);
              return FilterChip(
                label: Text(topic.name),
                selected: selected,
                onSelected: (value) {
                  setState(() {
                    if (value) {
                      _selectedTopicIds.add(topic.id);
                    } else {
                      _selectedTopicIds.remove(topic.id);
                    }
                  });
                },
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildGuidelinesStep(BuildContext context) {
    final c = context.hearthColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _guidelines.title,
          style: context.textTheme.headlineSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'Version ${_guidelines.version}',
          style: context.textTheme.labelSmall,
        ),
        const SizedBox(height: HearthSpacing.md),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(HearthSpacing.md),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(HearthRadius.card),
            border: Border.all(color: c.borderHairline),
          ),
          child: Text(
            _guidelines.bodyMarkdown,
            style: context.textTheme.bodyLarge,
          ),
        ),
        const SizedBox(height: HearthSpacing.md),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _acceptedGuidelines,
          onChanged: (value) =>
              setState(() => _acceptedGuidelines = value ?? false),
          title: const Text('I agree to follow Hearth’s Community Guidelines'),
          subtitle: const Text(
            'Required before joining rooms or posting in communities.',
          ),
        ),
      ],
    );
  }
}
