import 'package:flutter/material.dart';
import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/deadline.dart';
import 'package:tracktify/core/models/member.dart';
import 'package:tracktify/core/widgets/deadline_picker.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/project/subtask_draft.dart';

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
    }) {
  return Navigator.of(context).push<SubtaskDraft>(
    MaterialPageRoute(
      builder: (_) => SubtaskFormPage(members: members),
    ),
  );
}

class SubtaskFormPage extends StatefulWidget {
  final List<Member> members;

  const SubtaskFormPage({super.key, this.members = const []});

  @override
  State<SubtaskFormPage> createState() => _SubtaskFormPageState();
}

class _SubtaskFormPageState extends State<SubtaskFormPage> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _search = TextEditingController();
  final _selectedAssigneeIds = <String>{};
  DateTime? _dueDate;
  String? _titleError;
  String _query = '';

  List<Member> get _eligibleMembers =>
      widget.members.where((m) => m.role == 'member').toList();

  List<Member> get _filteredMembers {
    final q = _query.trim().toLowerCase();
    return _eligibleMembers.where((m) {
      if (_selectedAssigneeIds.contains(m.userId)) return false;
      if (q.isEmpty) return true;
      final name = (m.fullName ?? '').toLowerCase();
      final email = (m.email ?? '').toLowerCase();
      return name.contains(q) || email.contains(q);
    }).toList();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await pickDeadline(context, _dueDate);
    if (picked != null && mounted) {
      setState(() => _dueDate = picked);
    }
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = 'Enter a subtask title.');
      return;
    }
    final desc = _description.text.trim();
    Navigator.of(context).pop(
      SubtaskDraft(
        title: title,
        description: desc.isEmpty ? null : desc,
        dueDate: _dueDate,
        assigneeIds: _selectedAssigneeIds.toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedMembers = _eligibleMembers
        .where((m) => _selectedAssigneeIds.contains(m.userId))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Add Subtask')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: _outline),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Title', style: _labelStyle),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _title,
                    style: _bodyStyle,
                    textInputAction: TextInputAction.next,
                    decoration: _fieldDecoration.copyWith(
                      hintText: 'Enter a subtask title',
                      errorText: _titleError,
                    ),
                    onChanged: (v) {
                      if (_titleError != null && v.trim().isNotEmpty) {
                        setState(() => _titleError = null);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text('Description', style: _labelStyle),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _description,
                    style: _bodyStyle,
                    minLines: 3,
                    maxLines: 5,
                    decoration: _fieldDecoration.copyWith(
                      hintText: 'Enter a subtask description (optional)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Due Date', style: _labelStyle),
                  const SizedBox(height: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickDate,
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
                          Expanded(
                            child: Text(
                              _dueDate == null
                                  ? 'Select a due date and time'
                                  : formatDeadline(_dueDate!),
                              style: _bodyStyle,
                            ),
                          ),
                          if (_dueDate != null)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: () => setState(() => _dueDate = null),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: _outline),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Member Assignee',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  if (_eligibleMembers.isEmpty)
                    const Text(
                      'Select team members on the project first to assign them here.',
                      style: TextStyle(fontSize: 13, color: _secondary),
                    )
                  else ...[
                    TextField(
                      controller: _search,
                      style: _bodyStyle,
                      decoration: _fieldDecoration.copyWith(
                        hintText: 'Search member by name or email...',
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: 8),
                    for (final m in _filteredMembers)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(m.fullName ?? 'Unnamed member'),
                        subtitle: Text(m.email ?? ''),
                        trailing: IconButton(
                          icon: const Icon(Icons.person_add_outlined),
                          onPressed: () => setState(
                                () => _selectedAssigneeIds.add(m.userId),
                          ),
                        ),
                      ),
                    if (selectedMembers.isNotEmpty) ...[
                      const Divider(),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final m in selectedMembers)
                            InputChip(
                              label: Text(m.fullName ?? m.email ?? m.userId),
                              onDeleted: () => setState(
                                    () => _selectedAssigneeIds.remove(m.userId),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Save Subtask',
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}