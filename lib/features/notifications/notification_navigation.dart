import 'package:go_router/go_router.dart';

import 'notification_repository.dart';

class NotificationNavigation {
  const NotificationNavigation(this.repository);

  final NotificationRepository repository;

  Future<String> destination(InboxNotification item) async {
    if (item.type == 'invited') {
      final invitationId = item.invitationId;
      return invitationId == null || invitationId.isEmpty
          ? '/join'
          : '/join?invitation=${Uri.encodeQueryComponent(invitationId)}';
    }
    if (item.type == 'project_deleted') return '/home';
    final projectId = item.projectId;
    if (projectId == null || projectId.isEmpty) return '/home';
    if (!await repository.canOpenProject(projectId)) return '/home';
    final taskId = item.taskId;
    if (taskId != null &&
        taskId.isNotEmpty &&
        item.type != 'task_deleted' &&
        await repository.canOpenTask(projectId, taskId)) {
      return '/project/${Uri.encodeComponent(projectId)}?task=${Uri.encodeQueryComponent(taskId)}';
    }
    return '/project/${Uri.encodeComponent(projectId)}';
  }

  void open(GoRouter router, String destination) {
    if (router.state.uri.toString() == destination) return;
    if (router.state.uri.path == Uri.parse(destination).path &&
        destination.startsWith('/join')) {
      router.replace(destination);
      return;
    }
    if (destination == '/home' || destination.startsWith('/project/')) {
      router.go(destination);
    } else {
      router.push(destination);
    }
  }
}
