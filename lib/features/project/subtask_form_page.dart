import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/deadline.dart';
import '../../core/models/member.dart';
import '../../core/widgets/deadline_picker.dart';
import '../../core/widgets/primary_button.dart';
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

Future<SubtaskDraft?> showSubtaskFormPage(
  BuildContext context, {
  List<Member> members = const [],
}) => Navigator.of(context, rootNavigator: true).push<SubtaskDraft>(
  MaterialPageRoute(builder: (_) => SubtaskFormPage(members: members)),
);

class SubtaskFormPage extends StatefulWidget {
  const SubtaskFormPage({super.key, this.members = const []});

  final List<Member> members;

  @override
  State<SubtaskFormPage> createState() => _SubtaskFormPageState();
}

class _SubtaskFormPageState extends State<SubtaskFormPage> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _search = TextEditingController();
  final _titleFocus = FocusNode();
  final _assignees = <String>{};
  DateTime? _dueDate;
  bool _showTitleError = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _search.dispose();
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
        assigneeIds: _assignees.toList(),
      ),
    );
  }

  Future<void> _pickDueDate() async {
    final date = await pickDeadline(context, _dueDate);
    if (date != null && mounted) setState(() => _dueDate = date);
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final matches = widget.members.where((member) {
      return (member.fullName ?? '').toLowerCase().contains(query) ||
          (member.email ?? '').toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Subtask'),
        titleTextStyle: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: [
            _SectionCard(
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
                    errorText: _showTitleError
                        ? 'Enter a subtask title.'
                        : null,
                  ),
                  onChanged: (value) {
                    if (_showTitleError && value.trim().isNotEmpty) {
                      setState(() => _showTitleError = false);
                    }
                  },
                ),
                const SizedBox(height: 16),
                const Text('Subtask Description', style: _labelStyle),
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
            const SizedBox(height: 22),
            _SectionCard(
              children: [
                const Text(
                  'Task Assignee',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('subtask-assignee-search'),
                  controller: _search,
                  enabled: widget.members.isNotEmpty,
                  decoration: _fieldDecoration.copyWith(
                    hintText: 'Search by name or email...',
                    prefixIcon: const Icon(Icons.search, color: _secondary),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                if (widget.members.isEmpty)
                  const Text(
                    'Assignees can be selected after team members join the project.',
                    style: _bodyStyle,
                  )
                else if (matches.isEmpty)
                  const Text('No matching team members.', style: _bodyStyle)
                else
                  for (final member in matches)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        key: ValueKey('assignee-${member.userId}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          member.fullName ?? member.email ?? 'Member',
                        ),
                        subtitle: member.email == null
                            ? null
                            : Text(member.email!),
                        trailing: Icon(
                          _assignees.contains(member.userId)
                              ? Icons.check_circle
                              : Icons.add_circle_outline,
                          color: AppColors.navy,
                        ),
                        onTap: () => setState(() {
                          if (!_assignees.add(member.userId)) {
                            _assignees.remove(member.userId);
                          }
                        }),
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 20),
            PrimaryButton(label: 'Add Subtask', onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.all(color: _outline),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
