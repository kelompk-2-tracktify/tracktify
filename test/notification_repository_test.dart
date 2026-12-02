import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/notifications/notification_repository.dart';

class RecordingChannel extends Fake implements RealtimeChannel {
  final bindings =
      <PostgresChangeEvent, void Function(PostgresChangePayload)>{};
  late void Function(RealtimeSubscribeStatus, Object?) onStatus;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    List<PostgresChangeFilter>? filters,
    List<String>? select,
    required void Function(PostgresChangePayload) callback,
  }) {
    expect([schema, table], ['public', 'notifications']);
    expect(
      [filter?.type, filter?.column, filter?.value],
      [PostgresChangeFilterType.eq, 'user_id', 'alice'],
    );
    bindings[event] = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    onStatus = callback!;
    return this;
  }
}

class ChannelClient extends Fake implements SupabaseClient {
  final inbox = RecordingChannel();
  bool removed = false;

  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) => inbox;

  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    expect(channel, same(inbox));
    removed = true;
    return 'ok';
  }
}

void main() {
  test('Inbox subscribes to recipient INSERT and UPDATE, catches up on join, and removes its channel', () async {
    final client = ChannelClient();
    var refreshes = 0;
    final cancel = NotificationRepository(client)
        .subscribe('alice', () => refreshes++);
    expect(
      client.inbox.bindings.keys,
      unorderedEquals([PostgresChangeEvent.insert, PostgresChangeEvent.update]),
    );
    client.inbox.onStatus(RealtimeSubscribeStatus.subscribed, null);
    for (final binding in client.inbox.bindings.entries) {
      binding.value(
        PostgresChangePayload(
          schema: 'public',
          table: 'notifications',
          commitTimestamp: DateTime.utc(2030),
          eventType: binding.key,
          newRecord: {},
          oldRecord: {},
          errors: null,
        ),
      );
    }
    expect(refreshes, 3);
    await cancel();
    expect(client.removed, isTrue);
  });

  test('Actual SDK requests scope the inbox and both mutations to the signed-in user', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests =
        <({String method, Uri uri, String body, String? authorization})>[];
    final dates = ['2030-03-02T08:30:00+08:00', '2030-03-01T00:00:00Z'];
    server.listen((http) async {
      requests.add((
        method: http.method,
        uri: http.uri,
        body: await utf8.decoder.bind(http).join(),
        authorization: http.headers.value('authorization'),
      ));
      http.response.headers.contentType = ContentType.json;
      if (http.method == 'GET') {
        final selected = http.uri.queryParameters['id'];
        http.response.write(
          jsonEncode([
            for (final date in dates)
              if (selected == null || selected == 'eq.$date')
                {
                  'id': date,
                  'type': 'deadline_1d',
                  'project_id': 'project-1',
                  'title': 'Reminder',
                  'body': 'Due soon',
                  'created_at': date,
                  'is_read': date == dates.last,
                },
          ]),
        );
      } else {
        http.response.statusCode = HttpStatus.noContent;
      }
      await http.response.close();
    });
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
    );
    addTearDown(client.dispose);
    final repo = NotificationRepository(client);
    await expectLater(repo.delete('n1'), throwsStateError);
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'test-session-token',
        'token_type': 'bearer',
        'refresh_token': 'local',
        'user': {'id': 'alice'},
      }),
    );
    await expectLater(repo.fetchInbox('bob'), throwsStateError);
    await expectLater(repo.fetchById(dates.first, 'bob'), throwsStateError);
    final items = await repo.fetchInbox('alice');
    expect(items.map((n) => n.id), dates);
    expect(items.first.type, 'deadline_1d');
    expect(items.first.projectId, 'project-1');
    expect(items.first.createdAt, DateTime.utc(2030, 3, 2, 0, 30));
    expect([items.first.title, items.first.body], ['Reminder', 'Due soon']);
    expect(items.map((n) => n.isRead), [false, true]);
    expect((await repo.fetchById(dates.first, 'alice'))?.id, dates.first);
    expect(await repo.fetchById('missing', 'alice'), isNull);
    await repo.markRead('n1');
    await repo.delete('n2');
    expect(requests.map((r) => r.method), [
      'GET',
      'GET',
      'GET',
      'PATCH',
      'DELETE',
    ]);
    for (final request in requests) {
      expect(request.uri.path, '/rest/v1/notifications');
      expect(request.uri.queryParameters['user_id'], 'eq.alice');
      expect(request.authorization, 'Bearer test-session-token');
    }
    expect(
      requests.first.uri.queryParameters['order'],
      'created_at.desc.nullslast,id.desc.nullslast',
    );
    expect(requests[1].uri.queryParameters['id'], 'eq.${dates.first}');
    expect(requests[2].uri.queryParameters['id'], 'eq.missing');
    expect(requests[3].uri.queryParameters['id'], 'eq.n1');
    expect(jsonDecode(requests[3].body), {'is_read': true});
    expect(requests.last.uri.queryParameters['id'], 'eq.n2');
    expect(requests.last.body, isEmpty);
  });
}
