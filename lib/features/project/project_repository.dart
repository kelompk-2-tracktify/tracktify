import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/core/deadline.dart';
import 'package:tracktify/core/models/join_request.dart';
import 'package:tracktify/core/models/member.dart';
import 'package:tracktify/core/models/project.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/features/project/subtask_draft.dart';
import 'package:tracktify/features/project/task_assignee.dart';

typedef ProfileMap = Map<String, dynamic>;

class SubtaskEditConflict implements Exception {
  const SubtaskEditConflict();
}

class InviteFailure implements Exception {
  final String message;
  InviteFailure(this.message);
  @override
  String toString() => message;
}

class ProjectRepository {
  final SupabaseClient _client;

  ProjectRepository(this._client);

  String get _currentUserId {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Please sign in to continue.');
    return user.id;
  }

  Future<List<ProfileMap>> searchProfilesByEmail(String query) async {
    final term = query.trim();
    if (term.length < 3) return [];
    final literal = _escapeEmailTerm(term);
    return await _client
        .from('profiles')
        .select('id, full_name, email, avatar_url')
        .ilike('email', '%$literal%')
        .neq('id', _currentUserId)
        .order('email', ascending: true)
        .order('id', ascending: true)
        .limit(20);
  }

  String _escapeEmailTerm(String term) =>
      term.replaceAllMapped(RegExp(r'[\\%_*]'), (match) => '\\${match[0]}');

  Future<List<Member>> searchProjectMembersByEmail(
      String projectId,
      String query,
      ) async {
    final term = query.trim();
    if (term.length < 3) return [];
    final rows = await _client
        .from('project_members')
        .select(
      'project_id,user_id,role,profiles!inner(full_name,email,avatar_url)',
    )
        .eq('project_id', projectId)
        .eq('role', 'member')
        .ilike('profiles.email', '%${_escapeEmailTerm(term)}%')
        .order('user_id')
        .limit(20);
    return rows.map(Member.fromJson).toList();
  }

  Future<List<TaskAssignee>> fetchTaskAssignees(
      String projectId,
      String taskId,
      ) async {
    final rows = await _client
        .from('task_assignees')
        .select(
      'task_id,project_id,user_id,is_required,project_members(profiles(full_name,email,avatar_url))',
    )
        .eq('project_id', projectId)
        .eq('task_id', taskId)
        .order('user_id');
    return rows.map(TaskAssignee.fromJson).toList();
  }

  Future<void> assignMemberToSubtask(
      String projectId,
      String taskId,
      String userId,
      ) async {
    await _client.from('task_assignees').upsert({
      'project_id': projectId,
      'task_id': taskId,
      'user_id': userId,
      'is_required': true,
    }, onConflict: 'task_id,user_id');
  }

  Future<void> removeSubtaskAssignee(
      String projectId,
      String taskId,
      String userId,
      ) async {
    await _client
        .from('task_assignees')
        .delete()
        .eq('project_id', projectId)
        .eq('task_id', taskId)
        .eq('user_id', userId)
        .select('user_id')
        .single();
  }

  Future<void> joinSubtask(String projectId, String taskId) async {
    await _client.from('task_assignees').insert({
      'project_id': projectId,
      'task_id': taskId,
      'user_id': _currentUserId,
      'is_required': false,
    });
  }

  Future<void> leaveSubtask(String projectId, String taskId) async {
    final removed = await _client
        .from('task_assignees')
        .delete()
        .eq('project_id', projectId)
        .eq('task_id', taskId)
        .eq('user_id', _currentUserId)
        .eq('is_required', false)
        .select('user_id')
        .maybeSingle();
    if (removed == null) throw StateError('No voluntary assignment to leave.');
  }

  Future<void> updateSubtaskDetails(
      Task original, {
        required String title,
        required String? description,
        required DateTime? dueDate,
      }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) throw ArgumentError('Enter a subtask title.');
    final previous = original.toInsertJson();
    final date = serializeDeadline(dueDate);
    final changes = {
      if (trimmedTitle != original.title.trim()) 'title': trimmedTitle,
      if ((description ?? '').trim() != (original.description ?? '').trim())
        'description': description?.trim(),
      if (date != previous['due_date']) 'due_date': date,
    };
    if (changes.isEmpty) return;
    await _updateEditedColumns(
      original.projectId,
      original.id,
      changes,
      previous,
    );
  }

  Future<void> _updateEditedColumns(
      String projectId,
      String taskId,
      Map<String, String?> changes,
      Map<String, dynamic> previous,
      ) async {
    var update = _client
        .from('tasks')
        .update(changes)
        .eq('project_id', projectId)
        .eq('id', taskId);
    for (final column in changes.keys) {
      final oldValue = previous[column];
      update = oldValue == null
          ? update.isFilter(column, null)
          : update.eq(column, oldValue);
    }
    final rows = await update.select('id');
    if (rows.isEmpty) {
      throw const SubtaskEditConflict();
    }
  }

  Future<void> updateSubtaskStatus(
      String projectId,
      String taskId,
      String status, {
        String? expectedStatus,
      }) async {
    const allowed = {
      TaskStatus.todo,
      TaskStatus.inProgress,
      TaskStatus.completed,
      TaskStatus.cancelled,
    };
    if (!allowed.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Invalid subtask status.');
    }
    if (expectedStatus != null) {
      await _updateEditedColumns(
        projectId,
        taskId,
        {'status': status},
        {'status': expectedStatus},
      );
      return;
    }
    await _client
        .from('tasks')
        .update({'status': status})
        .eq('project_id', projectId)
        .eq('id', taskId)
        .select('id')
        .single();
  }

  Future<void> leaveProject(String projectId) async {
    final removed = await _client
        .from('project_members')
        .delete()
        .eq('project_id', projectId)
        .eq('user_id', _currentUserId)
        .eq('role', 'member')
        .select('user_id')
        .maybeSingle();
    if (removed == null) {
      throw StateError(
        'You can only leave a project where you have the member role.',
      );
    }
  }

  /// Mengirim judul subtask sesuai urutan pada form dan mengembalikan UUID proyek.
  Future<String> createProject({
    required String name,
    String? description,
    DateTime? dueDate,
    List<String> memberIds = const [],
    List<String> subtasks = const [],
    List<SubtaskDraft> subtaskDetails = const [],
  }) async {
    final otherMembers = memberIds.toSet()..remove(_currentUserId);
    final projectId = await _client.rpc<String>(
      'create_project_with_details',
      params: {
        'p_name': name.trim(),
        'p_description': description?.trim(),
        'p_due_date': serializeDeadline(dueDate),
        'p_member_ids': otherMembers.toList(),
        'p_subtasks': subtaskDetails.isEmpty ? subtasks : <String>[],
      },
    );
    if (subtaskDetails.isNotEmpty) {
      try {
        await _client.from('tasks').insert([
          for (final task in subtaskDetails)
            {
              'project_id': projectId,
              'title': task.title.trim(),
              'description': task.description,
              'due_date': serializeDeadline(task.dueDate),
              'pending_assignee_ids': task.assigneeIds.toSet().toList(),
            },
        ]);
      } catch (_) {
        try {
          await deleteProject(projectId);
        } catch (_) {}
        rethrow;
      }
    }
    return projectId;
  }

  Future<List<Project>> fetchMyProjects() async {
    final rows = await _client
        .from('projects')
        .select(
      '*, tasks(*), my_membership:project_members!inner(user_id), '
          'project_members(project_id, user_id, role, profiles(full_name, avatar_url))',
    )
        .eq('my_membership.user_id', _currentUserId)
        .order('role', ascending: true, referencedTable: 'project_members')
        .order('user_id', referencedTable: 'project_members')
        .order('created_at', ascending: false);
    return rows.map(Project.fromJson).toList();
  }

  Future<Project?> fetchProject(String id) async {
    final row = await _client
        .from('projects')
        .select(
      '*, tasks(*), my_membership:project_members!inner(user_id), '
          'project_members(project_id,user_id,role,profiles(full_name,email,avatar_url))',
    )
        .eq('id', id)
        .eq('my_membership.user_id', _currentUserId)
        .order('created_at', referencedTable: 'tasks', ascending: true)
        .order('id', referencedTable: 'tasks', ascending: true)
        .order('role', referencedTable: 'project_members', ascending: true)
        .order('user_id', referencedTable: 'project_members', ascending: true)
        .maybeSingle();
    return row == null ? null : Project.fromJson(row);
  }

  Future<List<JoinRequest>> pendingRequests(String projectId) async {
    final rows = await _client
        .from('join_requests')
        .select('*, profiles(full_name,email)')
        .eq('project_id', projectId)
        .eq('status', 'pending')
        .order('created_at', ascending: true);
    return rows.map(JoinRequest.fromJson).toList();
  }

  Future<void> updateProject(
      String id, {
        required String name,
        required String description,
        required DateTime? dueDate,
        required String status,
      }) async {
    await _client
        .from('projects')
        .update({
      'name': name.trim(),
      'description': description.trim(),
      'due_date': serializeDeadline(dueDate),
      'status': status,
    })
        .eq('id', id)
        .select('id')
        .single();
  }

  Future<void> deleteProject(String id) async {
    await _client.from('projects').delete().eq('id', id).select('id').single();
  }

  Future<void> addSubtask(
      String projectId,
      String title, {
        String? description,
        DateTime? dueDate,
        List<String> assigneeIds = const [],
      }) async {
    if (title.trim().isEmpty) throw ArgumentError('Enter a subtask title.');
    final row = await _client
        .from('tasks')
        .insert({
      'project_id': projectId,
      'title': title.trim(),
      'description': description?.trim(),
      'due_date': serializeDeadline(dueDate),
    })
        .select('id')
        .single();
    final taskId = row['id'] as String;
    try {
      for (final userId in assigneeIds.toSet()) {
        await assignMemberToSubtask(projectId, taskId, userId);
      }
    } catch (_) {
      try {
        await deleteSubtask(projectId, taskId);
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> deleteSubtask(String projectId, String id) async {
    await _client
        .from('tasks')
        .delete()
        .eq('project_id', projectId)
        .eq('id', id)
        .select('id')
        .single();
  }

  Future<void> removeMember(String projectId, String userId) async {
    if (userId == _currentUserId) throw StateError('Cannot remove yourself.');
    await _client
        .from('project_members')
        .delete()
        .eq('project_id', projectId)
        .eq('user_id', userId)
        .eq('role', 'member')
        .select('user_id')
        .single();
  }

  Future<void> declineRequest(String projectId, String id) async {
    await _client
        .from('join_requests')
        .update({'status': 'declined'})
        .eq('project_id', projectId)
        .eq('id', id)
        .eq('status', 'pending')
        .select('id')
        .single();
  }

  Future<void> inviteByEmail(String projectId, String email) async {
    try {
      await _client.rpc(
        'invite_by_email',
        params: {'p_project_id': projectId, 'p_email': email.trim()},
      );
    } on PostgrestException catch (e) {
      final m = e.message;
      if (m.contains('ALREADY_MEMBER')) {
        throw InviteFailure('This person is already a member.');
      }
      if (m.contains('ALREADY_INVITED')) {
        throw InviteFailure('An invitation is already pending for this email.');
      }
      if (m.contains('INVALID_EMAIL')) {
        throw InviteFailure('Enter a valid email address.');
      }
      if (m.contains('NOT_ADMIN')) {
        throw InviteFailure('Only admins can invite members.');
      }
      if (e.code == 'PGRST202') {
        throw InviteFailure(
          'Invitations are unavailable. The database function must be installed.',
        );
      }
      throw InviteFailure('Could not send the invitation. Try again.');
    }
  }

  Future<void> approveRequest(String id) async {
    await _client.rpc('approve_join_request', params: {'p_request_id': id});
  }
}

final projectRepositoryProvider = Provider(
      (ref) => ProjectRepository(Supabase.instance.client),
);