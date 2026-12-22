import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../auth/auth_controller.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _bioController;
  final Set<String> _languages = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(authControllerProvider).profile;
    _nameController = TextEditingController(text: profile?.displayName ?? '');
    _usernameController = TextEditingController(text: profile?.username ?? '');
    _bioController = TextEditingController(text: profile?.bio ?? '');
    _languages.addAll(profile?.languages ?? const ['en']);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref.read(hearthRepositoryProvider).updateMyProfile(
            displayName: _nameController.text,
            username: _usernameController.text,
            bio: _bioController.text,
            languages: _languages.toList(),
          );
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update profile: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(hearthRepositoryProvider).isConfigured;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Display name'),
              validator: (v) => (v ?? '').trim().length < 2
                  ? 'Enter at least 2 characters.'
                  : null,
            ),
            const SizedBox(height: HearthSpacing.md),
            TextFormField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: 'Username (optional)',
                prefixText: '@',
              ),
            ),
            const SizedBox(height: HearthSpacing.md),
            TextFormField(
              controller: _bioController,
              maxLines: 3,
              maxLength: 240,
              decoration: const InputDecoration(
                labelText: 'Short bio',
                hintText: 'Share a sentence or two about your interests.',
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            Text('Spoken languages', style: context.textTheme.titleSmall),
            const SizedBox(height: HearthSpacing.xs),
            Wrap(
              spacing: HearthSpacing.xs,
              runSpacing: HearthSpacing.xs,
              children: CuratedCatalog.languages.map((lang) {
                final selected = _languages.contains(lang.code);
                return FilterChip(
                  label: Text(lang.label),
                  selected: selected,
                  onSelected: (value) {
                    setState(() {
                      if (value) {
                        _languages.add(lang.code);
                      } else if (_languages.length > 1) {
                        _languages.remove(lang.code);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: HearthSpacing.xl),
            HearthButton(
              label: 'Save changes',
              expanded: true,
              loading: _saving,
              onPressed: configured ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}
