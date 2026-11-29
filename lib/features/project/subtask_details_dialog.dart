import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/member.dart';
import '../../core/models/task.dart';
import '../task_list/task_list_providers.dart';
import 'project_repository.dart';
import 'task_assignee.dart';
import 'task_details_providers.dart';

const subtaskStatusLabels = {
  TaskStatus.todo: 'To Do',
  TaskStatus.inProgress: 'In Progress',
  TaskStatus.completed: 'Completed',
  TaskStatus.cancelled: 'Cancelled',
};

class SubtaskDetailsDialog extends ConsumerStatefulWidget {
  final Task task;
  final bool isAdmin;
  final String userId;

  const SubtaskDetailsDialog({
    super.key,
    required this.task,
    required this.isAdmin,
    required this.userId,
  });

  @override
  ConsumerState<SubtaskDetailsDialog> createState() =>
      _SubtaskDetailsDialogState();
}

class _SubtaskDetailsDialogState extends ConsumerState<SubtaskDetailsDialog> {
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

  ProjectRepository get repo => ref.read(projectRepositoryProvider);
  String get project => widget.task.projectId;
  String get taskId => widget.task.id;

  @override
  void initState() {
    super.initState();
    _resetTask(widget.task);
    _load();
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

  Future<void> _submit({
    Future<void> Function()? memberAction,
    String? actionLabel,
  }) async {
    if (_saving || !_ready || _hasConflict) return;
    final title = _title.text.trim();
    if (widget.isAdmin && title.isEmpty) {
      setState(() => _titleError = 'Enter a subtask title.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var step = actionLabel ?? 'save subtask details';
    try {
      if (memberAction != null) {
        await memberAction();
      } else {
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
        for (final id in _original.keys.where(
          (id) => !_draft.containsKey(id),
        )) {
          step = 'remove an assignee';
          await repo.removeSubtaskAssignee(project, taskId, id);
        }
        for (final id in _draft.keys.where(
          (id) => !_original.containsKey(id) || _promoted.contains(id),
        )) {
          step = 'assign a member';
          await repo.assignMemberToSubtask(project, taskId, id);
        }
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
    final initial = _deadline ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year < 1900 ? initial.year : 1900),
      lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
    );
    if (mounted && picked != null) setState(() => _deadline = picked);
  }

  String get deadlineLabel => _deadline == null
      ? 'No deadline'
      : MaterialLocalizations.of(context).formatMediumDate(_deadline!);

  Widget _statusControl() => DropdownButtonFormField<String>(
    initialValue: _status,
    decoration: const InputDecoration(labelText: 'Status'),
    items: [
      for (final entry in subtaskStatusLabels.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (value) {
      if (value == null || value == _status) return;
      if (widget.isAdmin) {
        setState(() => _status = value);
      } else {
        _submit(
          actionLabel: 'update status',
          memberAction: () => repo.updateSubtaskStatus(project, taskId, value),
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
        decoration: const InputDecoration(
          labelText: 'Search members by email',
          helperText: 'Enter at least 3 characters',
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

  Widget _content() {
    final admin = widget.isAdmin;
    final mine = _draft[widget.userId];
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
        if (_loading || _saving) const LinearProgressIndicator(),
        if (!_ready && !_loading)
          TextButton(
            onPressed: () => _load(reloadTask: true),
            child: const Text('Retry'),
          ),
        if (_ready) ...[
          if (admin) ...[
            TextField(
              controller: _title,
              onChanged: (value) {
                if (_titleError != null && value.trim().isNotEmpty) {
                  setState(() => _titleError = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Title',
                errorText: _titleError,
              ),
            ),
            TextField(
              controller: _description,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Deadline: $deadlineLabel'),
                ),
                if (_deadline != null)
                  IconButton(
                    tooltip: 'Clear deadline',
                    onPressed: () => setState(() => _deadline = null),
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
          ] else ...[
            Text(_task.title, style: Theme.of(context).textTheme.titleMedium),
            Text(
              _description.text.isEmpty ? 'No description.' : _description.text,
            ),
            Text('Deadline: $deadlineLabel'),
          ],
          if (admin || mine != null)
            _statusControl()
          else
            Text('Status: ${subtaskStatusLabels[_status]}'),
          const Divider(),
          Text('Assignees', style: Theme.of(context).textTheme.titleMedium),
          if (_draft.isEmpty) const Text('No assignees yet.'),
          for (final a in _draft.values)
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
                  trailing: admin
                      ? IconButton(
                          tooltip: 'Remove assignee',
                          icon: const Icon(Icons.person_remove_outlined),
                          onPressed: () => setState(() {
                            _draft.remove(a.userId);
                            _promoted.remove(a.userId);
                          }),
                        )
                      : null,
                ),
                if (admin && !a.isRequired && !_promoted.contains(a.userId))
                  TextButton(
                    onPressed: () => setState(() => _promoted.add(a.userId)),
                    child: const Text('Jadikan wajib'),
                  ),
              ],
            ),
          if (admin)
            _memberSearch()
          else if (mine == null)
            FilledButton(
              onPressed: () => _submit(
                actionLabel: 'join subtask',
                memberAction: () => repo.joinSubtask(project, taskId),
              ),
              child: const Text('Saya akan mengerjakan'),
            )
          else if (!mine.isRequired)
            OutlinedButton(
              onPressed: () => _submit(
                actionLabel: 'leave subtask',
                memberAction: () => repo.leaveSubtask(project, taskId),
              ),
              child: const Text('Berhenti mengerjakan'),
            )
          else
            const Text('Ditugaskan oleh Admin'),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Subtask details'),
      content: SizedBox(
        width: 380,
        child: AbsorbPointer(
          absorbing: _saving,
          child: ExcludeFocus(excluding: _saving, child: _content()),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(widget.isAdmin ? 'Cancel' : 'Close'),
        ),
        if (widget.isAdmin)
          FilledButton(
            onPressed: _ready && !_saving && !_hasConflict
                ? () => _submit()
                : null,
            child: const Text('Save'),
          ),
      ],
    ),
  );
}
