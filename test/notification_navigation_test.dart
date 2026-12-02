import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:tracktify/features/notifications/notification_navigation.dart';
import 'package:tracktify/features/notifications/notification_repository.dart';
import 'package:tracktify/features/notifications/push_messaging_service.dart';

class NavigationRepository extends Fake implements NotificationRepository {
  final rows = <String, InboxNotification>{};
  final requests = <String>[];
  bool projectExists = true;
  bool taskExists = true;

  @override
  Future<InboxNotification?> fetchById(String id, String userId) async {
    requests.add('$userId/$id');
    return rows[id];
  }

  @override
  Future<bool> canOpenProject(String id) async => projectExists;

  @override
  Future<bool> canOpenTask(String projectId, String taskId) async => taskExists;
}

class TapClient extends Fake implements PushClient {
  final taps = StreamController<RemoteMessage>.broadcast(sync: true);
  RemoteMessage? launch;

  @override
  Stream<RemoteMessage> get opened => taps.stream;

  @override
  Stream<String> get registrations => const Stream.empty();

  @override
  Future<RemoteMessage?> initial() async => launch;

  @override
  Future<AuthorizationStatus> permission(bool request) async =>
      AuthorizationStatus.denied;
}

InboxNotification notification(
  String id,
  String type, {
  String? project,
  String? task,
  String? invitation,
}) => InboxNotification.fromRow({
  'id': id,
  'type': type,
  'title': type,
  'body': type,
  'created_at': '2030-01-01T00:00:00Z',
  'is_read': false,
  'project_id': project,
  'task_id': task,
  'invitation_id': invitation,
});

GoRouter testRouter() => GoRouter(
  initialLocation: '/landing',
  routes: [
    GoRoute(
      path: '/landing',
      builder: (_, _) => const Scaffold(body: Text('Landing')),
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => Scaffold(body: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/home', builder: (_, _) => const Text('Home')),
            GoRoute(
              path: '/project/:id',
              builder: (context, state) => Column(
                children: [
                  Text(
                    'Project ${state.pathParameters['id']} ${state.uri.queryParameters['task'] ?? ''}',
                  ),
                  TextButton(
                    onPressed: () => context.go('/home'),
                    child: const Text('Back'),
                  ),
                ],
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/profile', builder: (_, _) => const Text('Profile')),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/join',
      builder: (_, _) => const Scaffold(body: Text('Join')),
    ),
    GoRoute(
      path: '/notifications',
      builder: (_, _) => const Scaffold(body: Text('Notifications')),
    ),
  ],
);

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  tearDown(() => SharedPreferencesAsyncPlatform.instance = null);

  final types = [
    'deadline_1d',
    'deadline_12h',
    'deadline_1h',
    'deadline_weekly',
    'invited',
    'invite_accepted',
    'project_completed',
    'task_completed',
    'member_left',
    'member_removed',
    'task_created',
    'project_deleted',
    'task_deleted',
    'project_edited',
    'task_edited',
  ];

  test('All types use the same destination rules', () async {
    final repo = NavigationRepository();
    final navigation = NotificationNavigation(repo);
    for (final type in types) {
      final destination = await navigation.destination(
        notification(
          'n',
          type,
          project: 'p1',
          task: type.startsWith('deadline') ? 't1' : null,
        ),
      );
      if (type == 'invited') {
        expect(destination, '/join');
      } else if (type == 'project_deleted') {
        expect(destination, '/home');
      } else if (type.startsWith('deadline')) {
        expect(destination, '/project/p1?task=t1');
      } else {
        expect(destination, '/project/p1');
      }
    }
    repo.projectExists = false;
    expect(
      await navigation.destination(
        notification('n', 'task_edited', project: 'p1'),
      ),
      '/home',
    );
    repo.projectExists = true;
    repo.taskExists = false;
    expect(
      await navigation.destination(
        notification('n', 'task_completed', project: 'p1', task: 't1'),
      ),
      '/project/p1',
    );
    expect(
      await navigation.destination(
        notification('n', 'invited', invitation: 'i1'),
      ),
      '/join?invitation=i1',
    );
  });

  testWidgets('Cold start waits for login and opens project once', (
    tester,
  ) async {
    final repo = NavigationRepository()
      ..rows['n1'] = notification(
        'n1',
        'task_completed',
        project: 'p1',
        task: 't1',
      );
    final client = TapClient()
      ..launch = const RemoteMessage(data: {'notification_id': 'n1'});
    String? user;
    final service = PushMessagingService(client, (_, _) async {}, () => user);
    final router = testRouter();
    addTearDown(() {
      service.dispose();
      router.dispose();
      client.taps.close();
    });
    await tester.pumpWidget(
      PushNavigation(
        service: service,
        router: router,
        repository: repo,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/landing');
    user = 'alice';
    service.sessionChanged(user);
    router.go('/home');
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/project/p1?task=t1');
    expect(repo.requests, ['alice/n1']);
    client.taps.add(const RemoteMessage(data: {'notification_id': 'n1'}));
    await tester.pumpAndSettle();
    expect(repo.requests, ['alice/n1']);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/home');
  });

  testWidgets('Background callbacks navigate once and preserve Join Back', (
    tester,
  ) async {
    final repo = NavigationRepository()
      ..rows['invite'] = notification('invite', 'invited', project: 'p1')
      ..rows['deleted'] = notification(
        'deleted',
        'project_deleted',
        project: 'p1',
      );
    final client = TapClient();
    final service = PushMessagingService(
      client,
      (_, _) async {},
      () => 'alice',
    );
    service.sessionChanged('alice');
    final router = testRouter();
    addTearDown(() {
      service.dispose();
      router.dispose();
      client.taps.close();
    });
    router.go('/home');
    await tester.pumpWidget(
      PushNavigation(
        service: service,
        router: router,
        repository: repo,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    const invite = RemoteMessage(data: {'notification_id': 'invite'});
    client.taps.add(invite);
    client.taps.add(invite);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/join');
    expect(repo.requests, ['alice/invite']);
    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/home');
    client.taps.add(const RemoteMessage(data: {'notification_id': 'deleted'}));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/home');
    expect(repo.requests, ['alice/invite', 'alice/deleted']);
  });
}
