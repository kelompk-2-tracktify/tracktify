import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/deadline.dart';

import '../../app/theme.dart';
import '../../core/models/project.dart';
import '../task_list/task_list_providers.dart';
import 'project_repository.dart';
import 'subtask_details.dart';
import 'task_details_providers.dart';

const _muted = Color(0xff475a74);
const _pale = Color(0xfff1f5f9);
const _blue = Color(0xffdbeafe);
const _amber = Color(0xfffff2c7);
const _danger = Color(0xffb42318);

class TaskDetailsScreen extends ConsumerStatefulWidget {
  final String projectId;
  final String? highlightedTaskId;
  const TaskDetailsScreen({
    super.key,
    required this.projectId,
    this.highlightedTaskId,
  });

  @override
  ConsumerState<TaskDetailsScreen> createState() => _TaskDetailsScreenState();
}

class _TaskDetailsScreenState extends ConsumerState<TaskDetailsScreen> {
  bool _editing = false;

  @override
  void didUpdateWidget(TaskDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) _editing = false;
  }

  bool _busy = false;
  String get id => widget.projectId;
  ProjectRepository get repo => ref.read(projectRepositoryProvider);

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _refresh() {
    ref.invalidate(taskDetailsProvider(id));
    ref.invalidate(projectsProvider);
  }

  Future<void> _mutate(
    Future<void> Function() action,
    String success, {
    bool returnToList = false,
    String? failureMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final projectId = id;
    try {
      await action();
      container.invalidate(projectsProvider);
      container.invalidate(taskDetailsProvider(projectId));
      if (!mounted) return;
      _message(success);
      if (returnToList) context.go('/home');
    } catch (error) {
      if (!mounted) return;
      _message(
        failureMessage ??
            (error is PostgrestException && error.code == 'PGRST202'
                ? 'Approval is unavailable. The database function must be installed.'
                : 'Could not save the change. Refresh and try again.'),
      );
      if (failureMessage == null) _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(
    String title,
    String message,
    String label,
    Future<void> Function() action,
    String success, {
    bool returnToList = false,
    String? failureMessage,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _mutate(
        action,
        success,
        returnToList: returnToList,
        failureMessage: failureMessage,
      );
    }
  }

  Future<void> _add() async {
    String title = '';
    final form = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.pop(dialog, title.trim());
          }
        }

        return AlertDialog(
          title: const Text('Add subtask'),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Title'),
              onChanged: (v) => title = v,
              onFieldSubmitted: (_) => submit(),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Enter a subtask title.'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Add')),
          ],
        );
      },
    );
    if (result != null && mounted) {
      await _mutate(() => repo.addSubtask(id, result), 'Subtask added.');
    }
  }

  Future<void> _invite() async {
    String email = '';
    final form = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.pop(dialog, email.trim());
          }
        }

        return AlertDialog(
          title: const Text('Invite by email'),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              onChanged: (v) => email = v,
              onFieldSubmitted: (_) => submit(),
              validator: (v) {
                final t = (v ?? '').trim();
                return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                    ? null
                    : 'Enter a valid email address.';
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Send')),
          ],
        );
      },
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await repo.inviteByEmail(id, result);
      if (mounted) _message('Invitation sent to $result.');
    } on InviteFailure catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) _message('Project code copied.');
    } catch (_) {
      if (mounted) _message('Could not copy project code.');
    }
  }

  Widget _button(
    String label,
    VoidCallback action, {
    Color bg = AppColors.navy,
    Color fg = Colors.white,
    IconData? icon,
  }) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      minimumSize: const Size(48, 32),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    onPressed: _busy ? null : action,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 4)],
        Text(label),
      ],
    ),
  );

  Widget _badge(String text, {Color bg = _pale, Color fg = _muted}) =>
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

  Widget _box(Widget child, {bool highlighted = false}) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      border: Border.all(
        color: highlighted ? AppColors.navy : AppColors.fieldBorder,
        width: highlighted ? 2 : 1,
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );

  Widget _row(Widget leading, Widget trailing) => LayoutBuilder(
    builder: (context, size) {
      if (size.maxWidth < 245 ||
          MediaQuery.textScalerOf(context).scale(14) > 20) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [leading, trailing],
        );
      }
      return Row(
        children: [
          Expanded(child: leading),
          const SizedBox(width: 6),
          trailing,
        ],
      );
    },
  );

  Widget _heading(String text, [Widget? trailing]) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: _row(
      Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
      ),
      trailing ?? const SizedBox.shrink(),
    ),
  );

  Widget _person(String? name, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name?.trim().isNotEmpty == true ? name! : 'Unnamed user',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      Text(subtitle, style: const TextStyle(color: _muted, fontSize: 12)),
    ],
  );

  Widget _information(Project p, bool editing) {
    final (bg, fg) = switch (p.status) {
      'completed' => (const Color(0xffdcfce7), const Color(0xff166534)),
      'cancelled' => (const Color(0xfffee2e2), _danger),
      _ => (_amber, const Color(0xff854d0e)),
    };
    return _box(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          _row(
            Text(
              p.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            _badge(subtaskStatusLabels[p.status] ?? p.status, bg: bg, fg: fg),
          ),
          const SizedBox(height: 10),
          Text(
            p.description?.isNotEmpty == true
                ? p.description!
                : 'No description.',
            style: const TextStyle(color: _muted),
          ),
          if (p.dueDate != null) ...[
            const SizedBox(height: 8),
            Text('Deadline: ${formatDeadline(p.dueDate!)}'),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: _pale,
              border: Border.all(color: AppColors.fieldBorder),
            ),
            child: _row(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Project Code',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  Text(p.inviteCode),
                ],
              ),
              _button(
                'Copy Code',
                () => _copy(p.inviteCode),
                icon: Icons.copy_outlined,
                bg: _blue,
                fg: AppColors.navy,
              ),
            ),
          ),
          if (editing) ...[
            const Divider(),
            Wrap(
              spacing: 8,
              children: [
                _button(
                  'Edit Project',
                  () => context.push('/manage-task?id=$id'),
                  bg: const Color(0xff646970),
                ),
                _button(
                  'Delete All',
                  () => _confirm(
                    'Delete project?',
                    'Delete "${p.name}" and all its subtasks, memberships and requests?',
                    'Delete',
                    () => repo.deleteProject(id),
                    'Project deleted.',
                    returnToList: true,
                  ),
                  bg: _danger,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _requests(Project project) {
    final requests = ref.watch(pendingRequestsProvider(id));
    return requests.when(
      data: (items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            'Join Requests',
            _badge(
              '${items.length} pending',
              bg: _amber,
              fg: const Color(0xff854d0e),
            ),
          ),
          if (items.isEmpty) _box(const Text('No pending requests.')),
          for (final r in items)
            _box(
              _row(
                _person(
                  r.fullName,
                  [r.email, project.inviteCode].nonNulls.join(' · '),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    _button(
                      'Decline',
                      () => _mutate(
                        () => repo.declineRequest(id, r.id),
                        'Request declined.',
                      ),
                      bg: _pale,
                      fg: _muted,
                    ),
                    _button(
                      'Approve',
                      () => _mutate(
                        () => repo.approveRequest(r.id),
                        'Request approved.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      loading: () => Column(
        children: [_heading('Join Requests'), const LinearProgressIndicator()],
      ),
      error: (_, _) => Column(
        children: [
          _heading('Join Requests'),
          TextButton(
            onPressed: () => ref.invalidate(pendingRequestsProvider(id)),
            child: const Text('Could not load requests. Retry'),
          ),
        ],
      ),
    );
  }

  Widget _content(ProjectAccess access) {
    final p = access.project;
    final admin = access.isAdmin;
    final editing = admin && _editing;
    return RefreshIndicator(
      onRefresh: () async {
        _refresh();
        // AsyncValue renders the retry state if this refresh fails.
        await ref
            .read(taskDetailsProvider(id).future)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {});
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (admin && _busy) const LinearProgressIndicator(),
          _information(p, editing),
          _heading(
            'Subtask Management',
            editing ? _button('Add', _add, icon: Icons.add) : null,
          ),
          if (p.tasks.isEmpty) _box(const Text('No subtasks yet.')),
          for (final task in p.tasks)
            InkWell(
              onTap: _busy
                  ? null
                  : () {
                      final details = SubtaskDetails(
                        task: task,
                        isAdmin: admin,
                        editMode: editing,
                        userId: access.userId,
                      );
                      if (editing) {
                        Navigator.of(context, rootNavigator: true).push(
                          MaterialPageRoute<void>(builder: (_) => details),
                        );
                      } else {
                        showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => details,
                        );
                      }
                    },
              child: _box(
                _row(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(task.title),
                      if (task.dueDate != null)
                        Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_outlined,
                              size: 14,
                              color: _muted,
                              semanticLabel: 'Deadline',
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                formatDeadline(task.dueDate!),
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _badge(subtaskStatusLabels[task.status] ?? task.status),
                      if (editing)
                        IconButton(
                          tooltip: 'Delete subtask',
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 19,
                            color: _muted,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _confirm(
                                  'Delete subtask?',
                                  'Delete "${task.title}"?',
                                  'Delete',
                                  () => repo.deleteSubtask(id, task.id),
                                  'Subtask deleted.',
                                ),
                        ),
                    ],
                  ),
                ),
                highlighted: widget.highlightedTaskId == task.id,
              ),
            ),
          _heading(
            'Members Management',
            editing
                ? _button('Invite', _invite, icon: Icons.person_add_alt_1)
                : Text(
                    '${p.members.length} ${p.members.length == 1 ? 'member' : 'members'}',
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
          ),
          for (final member in p.members)
            _box(
              _row(
                _person(member.fullName, member.email ?? 'Email unavailable'),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _badge(
                      member.isAdmin ? 'Admin' : 'Member',
                      bg: member.isAdmin ? _blue : _pale,
                      fg: AppColors.navy,
                    ),
                    if (editing &&
                        member.role == 'member' &&
                        member.userId != access.userId)
                      IconButton(
                        tooltip: 'Remove member',
                        icon: const Icon(
                          Icons.person_remove_outlined,
                          size: 18,
                          color: _danger,
                        ),
                        onPressed: _busy
                            ? null
                            : () => _confirm(
                                'Remove member?',
                                'Remove ${member.fullName ?? member.email ?? 'this member'} and their assignments from this project?',
                                'Remove',
                                () => repo.removeMember(id, member.userId),
                                'Member removed.',
                              ),
                      ),
                  ],
                ),
              ),
            ),
          if (editing)
            _requests(p)
          else if (p.members.any(
            (m) => m.userId == access.userId && m.role == 'member',
          )) ...[
            const Divider(),
            if (_busy) const LinearProgressIndicator(),
            _button(
              'Leave Project',
              () => _confirm(
                'Leave this project?',
                'Leaving "${p.name}" will remove your membership and all of your subtask assignments in this project.',
                'Leave Project',
                () => repo.leaveProject(id),
                'You left the project.',
                returnToList: true,
                failureMessage: 'Could not leave the project. Check your connection and try again.',
              ),
              bg: _danger,
              icon: Icons.logout,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(taskDetailsProvider(id));
    final access = details.value;
    if (access != null) {
      ref.watch(
        projectChangesProvider((
          id: id,
          userId: access.userId,
          isAdmin: access.isAdmin,
        )),
      );
    }
    Widget unavailable(String message) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(onPressed: _refresh, child: const Text('Retry')),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text(
          'Task Details',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (access?.isAdmin == true)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _editing = !_editing),
              child: Text(_editing ? 'Done' : 'Edit'),
            ),
        ],
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
      ),
      body: SafeArea(
        child: details.when(
          skipLoadingOnReload: false,
          data: (access) => access == null
              ? unavailable('Project not found or access denied.')
              : _content(access),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => unavailable(
            e is FormatException
                ? e.message
                : 'Could not load project. Check your access and connection.',
          ),
        ),
      ),
    );
  }
}
