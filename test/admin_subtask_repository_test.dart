import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/features/project/project_repository.dart';

// Exercise the SDK's actual request serialization against a local HTTP endpoint.
typedef Request = ({String method, Uri uri, Map<String, dynamic> body});

void main() {
  late ProjectRepository repo;
  late Object Function(Request) respond;
  late List<Request> requests;

  setUp(() async {
    requests = [];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((http) async {
      final text = await utf8.decoder.bind(http).join();
      final request = (
        method: http.method,
        uri: http.uri,
        body: text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>,
      );
      requests.add(request);
      http.response.headers.contentType = ContentType.json;
      http.response.write(jsonEncode(respond(request)));
      await http.response.close();
    });
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
    );
    addTearDown(client.dispose);
    repo = ProjectRepository(client);
  });

  const original = Task(id: 't', projectId: 'p', title: 'First title');
  const scope = {'project_id': 'eq.p', 'id': 'eq.t', 'select': 'id'};

  test('Title edit sends only title and preserves concurrent edits to other columns', () async {
    final row = {
      'title': original.title,
      'description': 'New description',
      'due_date': '2030-06-01T07:30:00.000123Z',
    };
    respond = (r) {
      row.addAll(r.body.cast<String, String>());
      return [
        {'id': 't'},
      ];
    };
    await repo.updateSubtaskDetails(
      original,
      title: ' Review ',
      description: '',
      dueDate: null,
    );
    final patch = requests.single;
    expect(patch.method, 'PATCH');
    expect(patch.uri.path, '/rest/v1/tasks');
    expect(patch.uri.queryParameters, {...scope, 'title': 'eq.First title'});
    expect(patch.body, {'title': 'Review'});
    expect(row, {
      'title': 'Review',
      'description': 'New description',
      'due_date': '2030-06-01T07:30:00.000123Z',
    });
  });

  test('Optional fields use IS NULL and clearing a deadline sends an explicit null', () async {
    respond = (_) => [
      {'id': 't'},
    ];
    final date = DateTime.utc(2030, 6, 1, 7, 30, 0, 0, 123);
    await repo.updateSubtaskDetails(
      original,
      title: original.title,
      description: 'Note',
      dueDate: date,
    );
    expect(requests.single.body, {
      'description': 'Note',
      'due_date': '2030-06-01T07:30:00.000123Z',
    });
    expect(requests.single.uri.queryParameters, {
      ...scope,
      'description': 'is.null',
      'due_date': 'is.null',
    });

    final dated = Task(
      id: 't',
      projectId: 'p',
      title: original.title,
      dueDate: date,
    );
    await repo.updateSubtaskDetails(
      dated,
      title: dated.title,
      description: '',
      dueDate: null,
    );
    expect(requests.last.body, {'due_date': null});
    expect(requests.last.uri.queryParameters, {
      ...scope,
      'due_date': 'eq.2030-06-01T07:30:00.000123Z',
    });
    await repo.updateSubtaskDetails(
      original,
      title: original.title,
      description: '',
      dueDate: null,
    );
    expect(requests, hasLength(2));
  });

  test(
    'Subtask deadline conflicts use the previous instant including time',
    () async {
      final original = Task(
        id: 't',
        projectId: 'p',
        title: 'Review',
        dueDate: DateTime.parse('2030-06-01T15:30:00.000123+08:00'),
      );
      respond = (_) => [];
      await repo.updateSubtaskDetails(
        original,
        title: 'Review',
        description: null,
        dueDate: DateTime.parse('2030-06-01T07:30:00.000123Z').toLocal(),
      );
      expect(requests, isEmpty);
      await expectLater(
        repo.updateSubtaskDetails(
          original,
          title: 'Review',
          description: null,
          dueDate: DateTime.utc(2030, 6, 1, 8, 15),
        ),
        throwsA(isA<SubtaskEditConflict>()),
      );
      expect(
        requests.single.uri.queryParameters['due_date'],
        'eq.2030-06-01T07:30:00.000123Z',
      );
      expect(requests.single.body, {'due_date': '2030-06-01T08:15:00.000Z'});
    },
  );

  test('A stale title or status cannot overwrite the newer value', () async {
    final row = {'title': 'Concurrent title', 'status': 'completed'};
    respond = (r) {
      final column = r.body.keys.single;
      if (r.uri.queryParameters[column] != 'eq.${row[column]}') return [];
      row[column] = r.body[column] as String;
      return [
        {'id': 't'},
      ];
    };
    final conflict = throwsA(isA<SubtaskEditConflict>());
    await expectLater(
      repo.updateSubtaskDetails(
        original,
        title: 'Draft',
        description: null,
        dueDate: null,
      ),
      conflict,
    );
    await expectLater(
      repo.updateSubtaskStatus(
        'p',
        't',
        TaskStatus.inProgress,
        expectedStatus: original.status,
      ),
      conflict,
    );
    expect(requests.first.uri.queryParameters, {
      ...scope,
      'title': 'eq.First title',
    });
    expect(requests.last.uri.queryParameters, {...scope, 'status': 'eq.todo'});
    expect(row, {'title': 'Concurrent title', 'status': 'completed'});
  });

  test('Admin assignment writes are scoped to the requested project, task and member', () async {
    final rows = <Map<String, dynamic>>[];
    respond = (r) {
      if (r.method == 'POST') {
        rows.add(r.body);
        return [];
      }
      final filters = r.uri.queryParameters;
      rows.removeWhere(
        (row) => ['project_id', 'task_id', 'user_id'].every(
          (column) =>
              !filters.containsKey(column) ||
              filters[column] == 'eq.${row[column]}',
        ),
      );
      return {'user_id': 'a'};
    };
    await repo.assignMemberToSubtask('p', 't', 'a');
    await repo.assignMemberToSubtask('p', 't', 'b');
    await repo.assignMemberToSubtask('p', 'other', 'a');
    await repo.assignMemberToSubtask('other-project', 'another', 'a');
    expect(rows.every((row) => row['is_required'] == true), isTrue);
    expect(
      requests.every(
        (r) =>
            r.uri.path == '/rest/v1/task_assignees' &&
            r.uri.queryParameters['on_conflict'] == 'task_id,user_id',
      ),
      isTrue,
    );
    await repo.removeSubtaskAssignee('p', 't', 'a');
    expect(requests.last.method, 'DELETE');
    expect(requests.last.uri.queryParameters, {
      'project_id': 'eq.p',
      'task_id': 'eq.t',
      'user_id': 'eq.a',
      'select': 'user_id',
    });
    expect(rows.map((r) => (r['project_id'], r['task_id'], r['user_id'])), [
      ('p', 't', 'b'),
      ('p', 'other', 'a'),
      ('other-project', 'another', 'a'),
    ]);
  });

  test('Adding a subtask saves selected assignees once', () async {
    respond = (r) => r.uri.path == '/rest/v1/tasks' ? {'id': 'new'} : [];

    await repo.addSubtask(
      'p',
      ' Review ',
      description: 'Notes',
      assigneeIds: const ['a', 'a', 'b'],
    );

    expect(requests, hasLength(3));
    expect(requests.first.uri.path, '/rest/v1/tasks');
    expect(requests.first.body, {
      'project_id': 'p',
      'title': 'Review',
      'description': 'Notes',
      'due_date': null,
    });
    expect(requests.skip(1).map((r) => r.body['task_id']), ['new', 'new']);
    expect(requests.skip(1).map((r) => r.body['user_id']), ['a', 'b']);
  });
}
