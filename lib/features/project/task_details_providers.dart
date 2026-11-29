import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/project.dart';
import '../../core/models/task.dart';
import '../../core/models/join_request.dart';
import '../auth/auth_repository.dart';
import '../task_list/task_list_providers.dart';
import 'project_repository.dart';
import 'task_assignee.dart';

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

typedef ProjectAccess = ({Project project, bool isAdmin, String userId});

final taskDetailsProvider = FutureProvider.autoDispose
    .family<ProjectAccess?, String>((ref, id) async {
      if (!_uuid.hasMatch(id)) {
        throw const FormatException('Invalid project ID.');
      }
      final repository = ref.watch(projectRepositoryProvider);
      final user = await ref.watch(currentUserProvider.future);
      if (user == null || !ref.mounted) return null;
      final project = await repository.fetchProject(id);
      if (project == null) return null;
      final membership = project.members
          .where((m) => m.userId == user.id)
          .firstOrNull;
      if (membership == null) return null;
      return (project: project, isAdmin: membership.isAdmin, userId: user.id);
    }, retry: (_, _) => null);

typedef MemberSubtask = ({Task task, List<TaskAssignee> assignees});
typedef MemberSubtaskKey = ({String projectId, String taskId, String userId});

final memberSubtaskProvider = FutureProvider.autoDispose
    .family<MemberSubtask?, MemberSubtaskKey>((ref, key) async {
      final repository = ref.watch(projectRepositoryProvider);
      final access = await ref.watch(taskDetailsProvider(key.projectId).future);
      if (!ref.mounted || access == null || access.userId != key.userId) {
        return null;
      }
      final task = access.project.tasks
          .where((t) => t.id == key.taskId)
          .firstOrNull;
      if (task == null) return null;
      final assignees = await repository.fetchTaskAssignees(
        key.projectId,
        key.taskId,
      );
      return (task: task, assignees: assignees);
    }, retry: (_, _) => null);

final pendingRequestsProvider = FutureProvider.autoDispose
    .family<List<JoinRequest>, String>((ref, id) async {
      final repository = ref.watch(projectRepositoryProvider);
      final access = await ref.watch(taskDetailsProvider(id).future);
      if (!ref.mounted || access?.isAdmin != true) return [];
      return repository.pendingRequests(id);
    }, retry: (_, _) => null);

typedef ProjectSubscription = ({String id, String userId, bool isAdmin});

// Keep the channel independent of query invalidations so a refresh cannot
// repeatedly unsubscribe and rejoin the same channel.
final projectChangesProvider = Provider.autoDispose
    .family<void, ProjectSubscription>((ref, key) {
      final client = Supabase.instance.client;
      final channel = client.channel(
        'details-${key.id}-${key.userId}-${key.isAdmin}',
      );
      Timer? timer;
      void refresh() {
        if (!ref.mounted) return;
        timer?.cancel();
        timer = Timer(const Duration(milliseconds: 150), () {
          ref.invalidate(taskDetailsProvider(key.id));
          ref.invalidate(projectsProvider);
        });
      }

      for (final table in [
        'tasks',
        'task_assignees',
        'project_members',
        if (key.isAdmin) 'join_requests',
      ]) {
        for (final event in [
          PostgresChangeEvent.insert,
          PostgresChangeEvent.update,
        ]) {
          channel.onPostgresChanges(
            event: event,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'project_id',
              value: key.id,
            ),
            callback: (_) => refresh(),
          );
        }
        // DELETE may contain only the primary key and does not support filters.
        channel.onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: table,
          callback: (event) {
            final id = event.oldRecord['project_id'];
            if (id == null || id == key.id) refresh();
          },
        );
      }
      channel.subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) refresh();
      });
      ref.onDispose(() {
        timer?.cancel();
        unawaited(client.removeChannel(channel));
      });
    });
