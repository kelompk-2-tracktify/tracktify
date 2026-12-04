import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/deadline.dart';
import 'package:tracktify/core/models/member.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/core/widgets/deadline_picker.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/project/project_repository.dart';
import 'package:tracktify/features/project/task_assignee.dart';
import 'package:tracktify/features/project/task_details_providers.dart';
import 'package:tracktify/features/task_list/task_list_providers.dart';

const subtaskStatusLabels = {
  TaskStatus.todo: 'To Do',
  TaskStatus.inProgress: 'In Progress',
  TaskStatus.completed: 'Completed',
  TaskStatus.cancelled: 'Cancelled',
};

const _outline = Color(0xFFCBD9EA);
const _secondary = Color(0xFF475A74);
const _pale = Color(0xFFF1F5F9);
const _blue = Color(0xFFDBEAFE);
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

class SubtaskDetails extends ConsumerStatefulWidget {
  final Task task;
  final bool isAdmin;
  final bool editMode;
  final String userId;

  const SubtaskDetails({
    super.key,
    required this.task,
    required this.isAdmin,
    required this.editMode,
    required this.userId,
  });

  @override
  ConsumerState<SubtaskDetails> createState() => _SubtaskDetailsState();
}

class _SubtaskDetailsState extends ConsumerState<SubtaskDetails> {
  late Task _task;
  final _title = TextEditingController();
  final _description = TextEditingController();
  DateTime? _deadline;
  late String _status;
  Map<String, TaskAssignee> _original = {};
  Map<String, TaskAssignee> _draft = {};
  final _promoted = <String>{};
  AsyncValue<List<Member>>? _search;
  int _searchVersion = 0;
  String? _error;
  String? _titleError;
  bool _ready = false;
  bool _saving = false;
  bool _loading = true;
  bool _hasConflict = false;

  bool get _canEdit => widget.isAdmin && widget.editMode;
  bool get _hasDraft =>
      _title.text != _task.title ||
          _description.text != (_task.description ?? '') ||
          _deadline != _task.dueDate ||
          _status != _task.status ||
          _promoted.isNotEmpty ||
          _draft.length != _original.length ||
          _draft.keys.any((id) => !_original.containsKey(id));

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (mounted && discard == true) Navigator.pop(context);
  }

  ProjectRepository get repo => ref.read(projectRepositoryProvider);
  String get project => widget.task.projectId;
  String get taskId => widget.task.id;

  @override
  void initState() {
    super.initState();
    _resetTask(widget.task);
    if (_canEdit) _load();
  }

  void _resetTask(Task task) {
    _task = task;
    _title.text = task.title;
    _description.text = task.description ?? '';
    _deadline = task.dueDate;
    _status = task.status;
    _titleError = null;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _load({bool reloadTask = false, String? failure}) async {
    setState(() {
      _loading = true;
      _ready = false;
      _error = failure;
      _searchVersion++;
      _search = null;
    });
    try {
      final repository = repo;
      var task = _task;
      if (reloadTask) {
        final projectData = await repository.fetchProject(project);
        final latest = projectData?.tasks
            .where((t) => t.id == taskId)
            .firstOrNull;
        if (latest == null) throw StateError('Subtask no longer available.');
        task = latest;
      }
      final rows = await repository.fetchTaskAssignees(project, taskId);
      if (!mounted) return;
      setState(() {
        _resetTask(task);
        _original = {for (final row in rows) row.userId: row};
        _draft = Map.of(_original);
        _promoted.clear();
        _hasConflict = false;
        _ready = true;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _ready = _hasConflict;
          _error = [?failure, 'Could not load subtask: $error'].join('\n');
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _refresh() {
    ref.invalidate(taskDetailsProvider(project));
    ref.invalidate(
      memberSubtaskProvider((
      projectId: project,
      taskId: taskId,
      userId: widget.userId,
      )),
    );
    ref.invalidate(projectsProvider);
  }

  Future<void> _confirmReload() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Muat ulang subtask?'),
        content: const Text(
          'Perubahan lokal yang belum disimpan akan dibuang.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Muat Ulang'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _load(reloadTask: true);
  }

  Future<void> _submitMember(
      String actionLabel,
      Future<void> Function() action,
      ) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? failure;
    try {
      await action();
    } on SubtaskEditConflict {
      failure =
      'Status sudah berubah atau akses telah dicabut. Data terbaru dimuat ulang.';
    } catch (error) {
      failure =
      'Could not $actionLabel. Review the latest data before retrying.\n$error';
    } finally {
      if (mounted) {
        _refresh();
        setState(() {
          _saving = false;
          _error = failure;
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_saving || !_ready || _hasConflict) return;
    final title = _title.text.trim();
    if (_canEdit && title.isEmpty) {
      setState(() => _titleError = 'Enter a subtask title.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var step = 'save subtask details';
    try {
      final description = _description.text.trim();
      await repo.updateSubtaskDetails(
        _task,
        title: title,
        description: description,
        dueDate: _deadline,
      );
      if (_status != _task.status) {
        step = 'update status';
        await repo.updateSubtaskStatus(
          project,
          taskId,
          _status,
          expectedStatus: _task.status,
        );
      }
      for (final id in _original.keys.where((id) => !_draft.containsKey(id))) {
        step = 'remove an assignee';
        await repo.removeSubtaskAssignee(project, taskId, id);
      }
      for (final id in _draft.keys.where(
            (id) => !_original.containsKey(id) || _promoted.contains(id),
      )) {
        step = 'assign a member';
        await repo.assignMemberToSubtask(project, taskId, id);
      }
      if (!mounted) return;
      _refresh();
      Navigator.of(context).pop();
    } on SubtaskEditConflict {
      if (!mounted) return;
      _refresh();
      setState(() => _hasConflict = true);
    } catch (error) {
      if (!mounted) return;
      _refresh();
      await _load(
        reloadTask: true,
        failure:
        'Could not $step. Review the latest data before retrying.\n$error',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await pickDeadline(context, _deadline);
    if (mounted && picked != null) setState(() => _deadline = picked);
  }

  String _formatDeadline(DateTime? date) =>
      date == null ? 'No deadline' : formatDeadline(date);

  Widget _readOnlyField(String value, {int minLines = 1}) => InputDecorator(
    decoration: _fieldDecoration,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: minLines == 1 ? 20 : 72),
      child: Text(value, style: _bodyStyle),
    ),
  );

  Widget _badge(String text, {Color bg = _pale, Color fg = _secondary}) =>
      Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: fg,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _memberBox(TaskAssignee a) {
    final required = a.isRequired || _promoted.contains(a.userId);
    final name = a.fullName?.trim().isNotEmpty == true
        ? a.fullName!
        : 'Unnamed user';
    final subtitle = a.email ?? 'Email unavailable';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.fieldBorder),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: _secondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _badge(
            required ? 'Wajib' : 'Sukarela',
            bg: required ? _blue : _pale,
            fg: AppColors.navy,
          ),
        ],
      ),
    );
  }

  Widget _detailsCard(MemberSubtask? member) {
    final task = member?.task ?? _task;
    final deadline = _canEdit ? _deadline : task.dueDate;
    return _SectionCard(
      children: [
        const Text('Title', style: _labelStyle),
        const SizedBox(height: 4),
        if (_canEdit)
          TextField(
            controller: _title,
            style: _bodyStyle,
            onChanged: (value) {
              if (value.trim().isNotEmpty && _titleError != null) {
                setState(() => _titleError = null);
              }
            },
            decoration: _fieldDecoration.copyWith(
              hintText: 'Enter a subtask title',
              errorText: _titleError,
            ),
          )
        else
          _readOnlyField(task.title),
        const SizedBox(height: 16),
        const Text('Task Description', style: _labelStyle),
        const SizedBox(height: 4),
        if (_canEdit)
          TextField(
            controller: _description,
            style: _bodyStyle,
            minLines: 3,
            maxLines: 6,
            decoration: _fieldDecoration.copyWith(
              hintText: 'Enter a subtask description',
            ),
          )
        else
          _readOnlyField(
            (task.description ?? '').isEmpty
                ? 'No description.'
                : task.description!,
            minLines: 3,
          ),
        const SizedBox(height: 16),
        const Text('Due Date', style: _labelStyle),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _canEdit ? _pickDate : null,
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
                    deadline == null
                        ? (_canEdit
                        ? 'Select a due date and time'
                        : 'No deadline')
                        : _formatDeadline(deadline),
                    style: _bodyStyle,
                  ),
                ),
                if (_canEdit && deadline != null)
                  IconButton(
                    tooltip: 'Clear deadline',
                    onPressed: () => setState(() => _deadline = null),
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _statusControl(String displayedStatus) =>
      DropdownButtonFormField<String>(
        initialValue: displayedStatus,
        decoration: const InputDecoration(labelText: 'Status'),
        items: [
          for (final entry in subtaskStatusLabels.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) {
          if (value == null || value == displayedStatus) return;
          if (_canEdit) {
            setState(() => _status = value);
          } else {
            _submitMember(
              'update status',
                  () => repo.updateSubtaskStatus(
                project,
                taskId,
                value,
                expectedStatus: displayedStatus,
              ),
            );
          }
        },
      );

  Future<void> _searchMembers(String value) async {
    final version = ++_searchVersion;
    final term = value.trim();
    if (term.length < 3) {
      setState(() => _search = null);
      return;
    }
    setState(() => _search = const AsyncLoading());
    final result = await AsyncValue.guard(
          () => repo.searchProjectMembersByEmail(project, term),
    );
    if (mounted && version == _searchVersion) setState(() => _search = result);
  }

  Widget _memberSearch() => Column(
    children: [
      TextField(
        style: _bodyStyle,
        decoration: _fieldDecoration.copyWith(
          hintText: 'Search members by email...',
          prefixIcon: const Icon(Icons.search),
        ),
        onChanged: _searchMembers,
      ),
      if (_search != null)
        _search!.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => Text('Could not search members: $error'),
          data: (members) {
            final matches = members.where(
                  (m) => m.role == 'member' && !_draft.containsKey(m.userId),
            );
            if (matches.isEmpty) {
              return const Text('No matching members to add.');
            }
            return Column(
              children: [
                for (final m in matches)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(m.fullName ?? 'Unnamed user'),
                    subtitle: Text(m.email ?? 'Email unavailable'),
                    trailing: IconButton(
                      tooltip: 'Add required assignee',
                      icon: const Icon(Icons.person_add_outlined),
                      onPressed: () => setState(() {
                        _draft[m.userId] = TaskAssignee(
                          taskId: taskId,
                          projectId: project,
                          userId: m.userId,
                          fullName: m.fullName,
                          email: m.email,
                          isRequired: true,
                        );
                        if (_original[m.userId]?.isRequired == false) {
                          _promoted.add(m.userId);
                        }
                      }),
                    ),
                  ),
              ],
            );
          },
        ),
    ],
  );

  Widget _content([MemberSubtask? member]) {
    final assignees = (member?.assignees ?? _draft.values).toList();
    final status = member?.task.status ?? _status;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasConflict) ...[
          const Text(
            'Data subtask sudah diubah oleh Admin lain atau tidak lagi tersedia. Draft lokal tetap ditampilkan.',
          ),
          TextButton(
            onPressed: _loading ? null : _confirmReload,
            child: const Text('Muat Ulang Data Terbaru'),
          ),
        ],
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if ((_canEdit && _loading) || _saving) const LinearProgressIndicator(),
        if (_canEdit && !_ready && !_loading)
          TextButton(
            onPressed: () => _load(reloadTask: true),
            child: const Text('Retry'),
          ),
        if (_ready || member != null) ...[
          _detailsCard(member),
          const SizedBox(height: 22),
          if (_canEdit ||
              (!widget.isAdmin &&
                  assignees.any((a) => a.userId == widget.userId)))
            _statusControl(status)
          else
            Text('Status: ${subtaskStatusLabels[status]}'),
          const SizedBox(height: 22),
          if (_canEdit)
            _SectionCard(
              children: [
                const Text(
                  'Task Assignee',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                if (assignees.isEmpty) const Text('No assignees yet.'),
                for (final a in assignees)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(a.fullName ?? a.email ?? a.userId),
                        subtitle: Text(
                          a.isRequired || _promoted.contains(a.userId)
                              ? 'Wajib'
                              : 'Sukarela',
                        ),
                        trailing: IconButton(
                          tooltip: 'Remove assignee',
                          icon: const Icon(Icons.person_remove_outlined),
                          onPressed: () => setState(() {
                            _draft.remove(a.userId);
                            _promoted.remove(a.userId);
                          }),
                        ),
                      ),
                      if (!a.isRequired && !_promoted.contains(a.userId))
                        TextButton(
                          onPressed: () =>
                              setState(() => _promoted.add(a.userId)),
                          child: const Text('Jadikan wajib'),
                        ),
                    ],
                  ),
                _memberSearch(),
              ],
            )
          else ...[
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Task Assignee',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
                  ),
                ),
                Text(
                  '${assignees.length} ${assignees.length == 1 ? 'member' : 'members'}',
                  style: const TextStyle(color: _secondary, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (assignees.isEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.fieldBorder),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text('No assignees yet.'),
              )
            else
              for (final a in assignees) _memberBox(a),
            if (!widget.isAdmin) ...[
              const SizedBox(height: 8),
              Builder(
                builder: (context) {
                  final mine = assignees
                      .where((a) => a.userId == widget.userId)
                      .firstOrNull;
                  if (mine == null) {
                    return PrimaryButton(
                      label: 'Saya ingin mengerjakan',
                      loading: _saving,
                      onPressed: () => _submitMember(
                        'join subtask',
                            () => repo.joinSubtask(project, taskId),
                      ),
                    );
                  }
                  if (!mine.isRequired) {
                    return OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _submitMember(
                        'leave subtask',
                            () => repo.leaveSubtask(project, taskId),
                      ),
                      child: const Text('Berhenti mengerjakan'),
                    );
                  }
                  return const Text('Ditugaskan oleh Admin');
                },
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _memberContent() {
    final details = ref.watch(
      memberSubtaskProvider((
      projectId: project,
      taskId: taskId,
      userId: widget.userId,
      )),
    );
    return details.when(
      skipLoadingOnRefresh: false,
      data: (member) => member == null
          ? const Text('Subtask unavailable or project access revoked.')
          : _content(member),
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Could not load subtask. Check your access and connection.',
          ),
          TextButton(onPressed: _refresh, child: const Text('Retry')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = AbsorbPointer(
      absorbing: _saving,
      child: ExcludeFocus(
        excluding: _saving,
        child: _canEdit ? _content() : _memberContent(),
      ),
    );
    return PopScope<void>(
      canPop: !_saving && !(_canEdit && _hasDraft),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving && _canEdit && _hasDraft) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Subtask Details')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                if (_canEdit) ...[
                  const SizedBox(height: 20),
                  PrimaryButton(
                    label: 'Save Changes',
                    loading: _saving,
                    onPressed: _ready && !_hasConflict ? _submit : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;

  const _SectionCard({required this.children});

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
