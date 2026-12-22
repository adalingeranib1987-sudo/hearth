import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';

class GuidelinesScreen extends ConsumerStatefulWidget {
  const GuidelinesScreen({super.key});

  @override
  ConsumerState<GuidelinesScreen> createState() => _GuidelinesScreenState();
}

class _GuidelinesScreenState extends ConsumerState<GuidelinesScreen> {
  GuidelinesDocument _doc = const GuidelinesDocument(
    version: CuratedCatalog.currentGuidelinesFallbackVersion,
    title: 'Hearth Community Guidelines',
    bodyMarkdown: CuratedCatalog.platformGuidelinesFallback,
  );
  bool _loading = true;
  bool _accepting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) {
      setState(() => _loading = false);
      return;
    }
    try {
      final fetched = await repo.fetchCurrentGuidelines();
      if (mounted) {
        setState(() {
          _doc = fetched;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _accept() async {
    setState(() => _accepting = true);
    try {
      await ref.read(hearthRepositoryProvider).acceptGuidelines(_doc.version);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Accepted guidelines v${_doc.version}.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not record acceptance: $e')),
      );
    } finally {
      if (mounted) setState(() => _accepting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(hearthRepositoryProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Community Guidelines')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(HearthSpacing.lg),
              children: [
                Text(_doc.title, style: context.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Version ${_doc.version}',
                  style: context.textTheme.labelSmall,
                ),
                const SizedBox(height: HearthSpacing.md),
                Container(
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    borderRadius: BorderRadius.circular(HearthRadius.card),
                    border: Border.all(color: c.borderHairline),
                  ),
                  child: Text(
                    _doc.bodyMarkdown,
                    style: context.textTheme.bodyLarge,
                  ),
                ),
                if (repo.isConfigured && repo.currentUserId != null) ...[
                  const SizedBox(height: HearthSpacing.lg),
                  HearthButton(
                    label: 'Acknowledge guidelines v${_doc.version}',
                    loading: _accepting,
                    expanded: true,
                    onPressed: _accept,
                  ),
                ],
              ],
            ),
    );
  }
}
