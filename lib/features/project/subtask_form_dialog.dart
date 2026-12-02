import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/deadline.dart';
import '../../core/widgets/deadline_picker.dart';
import 'subtask_draft.dart';

const _outline = Color(0xFFCBD9EA);
const _secondary = Color(0xFF475A74);
const _bodyStyle = TextStyle(fontSize: 14, color: AppColors.text);
const _labelStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  color: AppColors.text,
);
const _fieldDecoration = InputDecoration(
  isDense: true,
  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
    borderSide: BorderSide(color: _outline),
  ),
);

Future<SubtaskDraft?> showSubtaskFormDialog(BuildContext context) =>
    showDialog<SubtaskDraft>(
      context: context,
      builder: (context) => const _SubtaskFormDialog(),
    );

class _SubtaskFormDialog extends StatefulWidget {
  const _SubtaskFormDialog();

  @override
  State<_SubtaskFormDialog> createState() => _SubtaskFormDialogState();
}

class _SubtaskFormDialogState extends State<_SubtaskFormDialog> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _titleFocus = FocusNode();
  DateTime? _dueDate;
  bool _showTitleError = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _showTitleError = true);
      _titleFocus.requestFocus();
      return;
    }
    final description = _description.text.trim();
    Navigator.pop(
      context,
      SubtaskDraft(
        title: title,
        description: description.isEmpty ? null : description,
        dueDate: _dueDate,
      ),
    );
  }

  Future<void> _pickDueDate() async {
    final date = await pickDeadline(context, _dueDate);
    if (date != null && mounted) setState(() => _dueDate = date);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.surface,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
    title: const Text('Add subtask'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: _outline),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Title', style: _labelStyle),
              const SizedBox(height: 4),
              TextField(
                key: const Key('subtask-title'),
                controller: _title,
                focusNode: _titleFocus,
                style: _bodyStyle,
                textInputAction: TextInputAction.next,
                decoration: _fieldDecoration.copyWith(
                  hintText: 'Enter a subtask title',
                  errorText: _showTitleError ? 'Enter a subtask title.' : null,
                ),
                onChanged: (value) {
                  if (_showTitleError && value.trim().isNotEmpty) {
                    setState(() => _showTitleError = false);
                  }
                },
              ),
              const SizedBox(height: 16),
              const Text('Task Description', style: _labelStyle),
              const SizedBox(height: 4),
              TextField(
                key: const Key('subtask-description'),
                controller: _description,
                style: _bodyStyle,
                minLines: 3,
                maxLines: 6,
                decoration: _fieldDecoration.copyWith(
                  hintText: 'Enter a subtask description',
                ),
              ),
              const SizedBox(height: 16),
              const Text('Due Date', style: _labelStyle),
              const SizedBox(height: 4),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _pickDueDate,
                child: InputDecorator(
                  decoration: _fieldDecoration,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                        color: _secondary,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          _dueDate == null
                              ? 'Select a due date and time'
                              : formatDeadline(_dueDate!),
                          style: _bodyStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Add')),
    ],
  );
}
