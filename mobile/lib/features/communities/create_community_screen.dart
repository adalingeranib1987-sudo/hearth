import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';

class CreateCommunityScreen extends ConsumerStatefulWidget {
  const CreateCommunityScreen({super.key});

  @override
  ConsumerState<CreateCommunityScreen> createState() =>
      _CreateCommunityScreenState();
}

class _CreateCommunityScreenState extends ConsumerState<CreateCommunityScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  final _guidelinesController = TextEditingController(
    text:
        'Be kind, stay on topic, respect host facilitation, and never share private information or record sessions without explicit consent.',
  );

  String _language = 'en';
  String _visibility = 'public';
  int _maxRoomSize = 12;
  final Set<String> _topicIds = {};
  List<Topic> _topics = const [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) return;
    try {
      final topics = await repo.fetchTopics();
      if (mounted) setState(() => _topics = topics);
    } catch (_) {
      // Non-fatal: community can still be created.
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _guidelinesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final created = await ref.read(hearthRepositoryProvider).createCommunity(
            name: _nameController.text,
            description: _descController.text,
            primaryLanguage: _language,
            visibility: _visibility,
            guidelinesText: _guidelinesController.text,
            maxRoomSize: _maxRoomSize,
            topicIds: _topicIds.toList(),
          );
      if (!mounted) return;
      context.pushReplacement('/communities/${created.id}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not create community: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Create community')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConfigNoticeBanner(
                      config: config,
                      onSetupTap: () => context.push('/setup'),
                    ),
                    if (!config.isSupabaseConfigured)
                      const SizedBox(height: HearthSpacing.md),
                    TextFormField(
                      controller: _nameController,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        labelText: 'Community name',
                        hintText: 'e.g. Evening Essays & Architecture',
                      ),
                      validator: (v) {
                        if ((v ?? '').trim().length < 3) {
                          return 'Name must be at least 3 characters.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    TextFormField(
                      controller: _descController,
                      maxLines: 3,
                      maxLength: 300,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                        hintText: 'What brings members together here?',
                      ),
                      validator: (v) {
                        if ((v ?? '').trim().length < 10) {
                          return 'Write a short description (at least 10 characters).';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    DropdownButtonFormField<String>(
                      initialValue: _language,
                      decoration: const InputDecoration(
                        labelText: 'Primary language',
                      ),
                      items: CuratedCatalog.languages
                          .map(
                            (lang) => DropdownMenuItem(
                              value: lang.code,
                              child: Text('${lang.label} (${lang.nativeLabel})'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _language = v);
                      },
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    DropdownButtonFormField<String>(
                      initialValue: _visibility,
                      decoration: const InputDecoration(
                        labelText: 'Membership visibility',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text('Public — anyone can join'),
                        ),
                        DropdownMenuItem(
                          value: 'request_to_join',
                          child: Text('Request to join — moderator approval'),
                        ),
                        DropdownMenuItem(
                          value: 'invite_only',
                          child: Text('Invite only — hidden from discovery'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _visibility = v);
                      },
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    Text(
                      'Max live room size: $_maxRoomSize participants',
                      style: context.textTheme.titleSmall,
                    ),
                    Slider(
                      value: _maxRoomSize.toDouble(),
                      min: 2,
                      max: 24,
                      divisions: 11,
                      label: '$_maxRoomSize',
                      onChanged: (val) =>
                          setState(() => _maxRoomSize = val.round()),
                    ),
                    if (_topics.isNotEmpty) ...[
                      const SizedBox(height: HearthSpacing.sm),
                      Text(
                        'Topics',
                        style: context.textTheme.titleSmall,
                      ),
                      const SizedBox(height: HearthSpacing.xs),
                      Wrap(
                        spacing: HearthSpacing.xs,
                        runSpacing: HearthSpacing.xs,
                        children: _topics.map((topic) {
                          final selected = _topicIds.contains(topic.id);
                          return FilterChip(
                            label: Text(topic.name),
                            selected: selected,
                            onSelected: (value) {
                              setState(() {
                                if (value) {
                                  _topicIds.add(topic.id);
                                } else {
                                  _topicIds.remove(topic.id);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: HearthSpacing.md),
                    ],
                    TextFormField(
                      controller: _guidelinesController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Community house rules',
                      ),
                      validator: (v) {
                        if ((v ?? '').trim().length < 10) {
                          return 'Include clear house rules for your community.';
                        }
                        return null;
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: HearthSpacing.sm),
                      Text(
                        _error!,
                        style: TextStyle(color: c.statusDanger, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: HearthSpacing.lg),
                    HearthButton(
                      label: 'Create community',
                      expanded: true,
                      loading: _saving,
                      onPressed: config.isSupabaseConfigured ? _submit : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
