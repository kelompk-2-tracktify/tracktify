import 'package:supabase_flutter/supabase_flutter.dart';

class InboxNotification {
  final String id;
  final String type;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool isRead;
  final String? projectId;
  final String? taskId;
  final String? invitationId;

  InboxNotification.fromRow(Map<String, dynamic> row)
    : id = row['id'] as String,
      type = row['type'] as String,
      title = row['title'] as String,
      body = row['body'] as String,
      createdAt = DateTime.parse(row['created_at'] as String),
      isRead = row['is_read'] as bool,
      projectId = row['project_id'] as String?,
      taskId = row['task_id'] as String?,
      invitationId = row['invitation_id'] as String?;
}

class NotificationRepository {
  final SupabaseClient _client;
  NotificationRepository(this._client);

  Future<InboxNotification?> fetchById(String id, String userId) async {
    if (userId != _userId) throw StateError('Inbox session changed');
    final row = await _client
        .from('notifications')
        .select(
          'id,type,title,body,created_at,is_read,project_id,task_id,invitation_id',
        )
        .eq('id', id)
        .eq('user_id', userId)
        .maybeSingle();
    return row == null ? null : InboxNotification.fromRow(row);
  }

  Future<bool> canOpenProject(String id) async =>
      await _client.from('projects').select('id').eq('id', id).maybeSingle() !=
      null;

  Future<bool> canOpenTask(String projectId, String taskId) async =>
      await _client
          .from('tasks')
          .select('id')
          .eq('project_id', projectId)
          .eq('id', taskId)
          .maybeSingle() !=
      null;

  Future<List<InboxNotification>> fetchInbox(String userId) async {
    if (userId != _userId) throw StateError('Inbox session changed');

    final items = <InboxNotification>[];
    const pageSize = 500;

    while (true) {
      final rows = await _client
          .from('notifications')
          .select(
            'id,type,title,body,created_at,is_read,project_id,task_id,invitation_id',
          )
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(items.length, items.length + pageSize - 1);

      items.addAll(rows.map(InboxNotification.fromRow));

      if (rows.length < pageSize) return items;
    }
  }

  Future<void> Function() subscribe(String userId, void Function() refresh) {
    final channel = _client.channel('notifications-$userId');

    for (final event in [
      PostgresChangeEvent.insert,
      PostgresChangeEvent.update,
    ]) {
      channel.onPostgresChanges(
        schema: 'public',
        table: 'notifications',
        event: event,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId,
        ),
        callback: (_) => refresh(),
      );
    }

    channel.subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed) refresh();
    });

    return () async {
      await _client.removeChannel(channel);
    };
  }

  String get _userId =>
      _client.auth.currentUser?.id ?? (throw StateError('Sign in required'));

  Future<void> markRead(String id) async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', _userId)
        .eq('id', id);
  }

  Future<void> delete(String id) async {
    await _client
        .from('notifications')
        .delete()
        .eq('user_id', _userId)
        .eq('id', id);
  }
}
