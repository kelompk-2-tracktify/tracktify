import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/core/models/project.dart';
import 'package:tracktify/core/models/join_request.dart';

class ProjectRepository {
  final SupabaseClient _client;

  ProjectRepository(this._client);

  String get _currentUserId {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Please sign in to continue.');
    return user.id;
  }

  Future<List<Map<String, dynamic>>> searchProfilesByEmail(String query) async {
    final term = query.trim();
    if (term.length < 3) return [];
    final literal = term.replaceAllMapped(
      RegExp(r'[\\%_*]'),
      (match) => '\\${match[0]}',
    );
    return await _client
        .from('profiles')
        .select('id, full_name, email, avatar_url')
        .ilike('email', '%$literal%')
        .neq('id', _currentUserId)
        .order('email', ascending: true)
        .order('id', ascending: true)
        .limit(20);
  }

  /// Mengirim judul subtask sesuai urutan pada form dan mengembalikan UUID proyek.
  Future<String> createProject({
    required String name,
    String? description,
    DateTime? dueDate,
    List<String> memberIds = const [],
    List<String> subtasks = const [],
  }) async {
    final otherMembers = memberIds.toSet()..remove(_currentUserId);
    return await _client.rpc<String>(
      'create_project_with_details',
      params: {
        'p_name': name.trim(),
        'p_description': description?.trim(),
        'p_due_date': dueDate?.toIso8601String().substring(0, 10),
        'p_member_ids': otherMembers.toList(),
        'p_subtasks': subtasks,
      },
    );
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
          'due_date': dueDate?.toIso8601String().substring(0, 10),
          'status': status,
        })
        .eq('id', id)
        .select('id')
        .single();
  }

  Future<void> deleteProject(String id) async {
    await _client.from('projects').delete().eq('id', id).select('id').single();
  }

  Future<void> addSubtask(String projectId, String title) async {
    if (title.trim().isEmpty) throw ArgumentError('Enter a subtask title.');
    await _client.from('tasks').insert({
      'project_id': projectId,
      'title': title.trim(),
    });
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

  Future<void> approveRequest(String id) async {
    await _client.rpc('approve_join_request', params: {'p_request_id': id});
  }
}

final projectRepositoryProvider = Provider(
  (ref) => ProjectRepository(Supabase.instance.client),
);
