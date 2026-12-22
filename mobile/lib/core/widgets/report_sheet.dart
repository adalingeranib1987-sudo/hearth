import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/curated_catalog.dart';
import '../providers.dart';
import '../theme/hearth_theme.dart';
import 'hearth_button.dart';

/// Opens a reusable modal sheet to report a user, community, room, or message.
Future<void> showReportSheet(
  BuildContext context, {
  required String targetType,
  required String targetId,
  required String targetLabel,
  String? blockableUserId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ReportSheet(
      targetType: targetType,
      targetId: targetId,
      targetLabel: targetLabel,
      blockableUserId: blockableUserId,
    ),
  );
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({
    required this.targetType,
    required this.targetId,
    required this.targetLabel,
    this.blockableUserId,
  });

  final String targetType;
  final String targetId;
  final String targetLabel;
  final String? blockableUserId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  String _selectedReason = CuratedCatalog.reportReasons.first.key;
  final _detailsController = TextEditingController();
  bool _alsoBlock = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final repo = ref.read(hearthRepositoryProvider);
      await repo.submitReport(
        targetType: widget.targetType,
        targetId: widget.targetId,
        reason: _selectedReason,
        details: _detailsController.text,
      );
      if (_alsoBlock && widget.blockableUserId != null) {
        await repo.blockUser(widget.blockableUserId!, reason: _selectedReason);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _alsoBlock
                ? 'Report submitted and member blocked.'
                : 'Report submitted for moderator review.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('HearthApiException', 'Error');
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        HearthSpacing.lg,
        0,
        HearthSpacing.lg,
        HearthSpacing.lg + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Report ${widget.targetType}',
              style: context.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Moderators review reports confidentially. Target: ${widget.targetLabel}',
              style: context.textTheme.bodyMedium,
            ),
            const SizedBox(height: HearthSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _selectedReason,
              decoration: const InputDecoration(labelText: 'Reason'),
              items: CuratedCatalog.reportReasons
                  .map(
                    (entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _selectedReason = value);
              },
            ),
            const SizedBox(height: HearthSpacing.sm),
            TextField(
              controller: _detailsController,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Additional context (optional)',
                hintText: 'Share only the facts moderators need to review.',
              ),
            ),
            if (widget.blockableUserId != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _alsoBlock,
                onChanged: (value) => setState(() => _alsoBlock = value ?? false),
                title: const Text('Also block this member'),
                subtitle: const Text(
                  'Hides their messages, blocks invitations, and warns before sharing rooms.',
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: HearthSpacing.xs),
              Text(
                _error!,
                style: TextStyle(color: c.statusDanger, fontSize: 13),
              ),
            ],
            const SizedBox(height: HearthSpacing.md),
            Row(
              children: [
                Expanded(
                  child: HearthButton(
                    label: 'Cancel',
                    variant: HearthButtonVariant.secondary,
                    onPressed: _submitting ? null : () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: HearthSpacing.sm),
                Expanded(
                  child: HearthButton(
                    label: 'Submit report',
                    variant: HearthButtonVariant.danger,
                    loading: _submitting,
                    onPressed: _submit,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
