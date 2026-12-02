import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
// Exercise the Material implementation used by TracktifyApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/notifications/notification_providers.dart';
import 'package:tracktify/features/notifications/notification_repository.dart';
import 'package:tracktify/features/notifications/notifications_screen.dart';
import 'package:tracktify/features/notifications/push_messaging_service.dart';
import 'package:tracktify/app/theme.dart';
import 'package:tracktify/features/task_list/task_list_providers.dart';
import 'package:tracktify/features/task_list/task_list_screen.dart';

InboxNotification item(
  String id, {
  bool read = false,
  String type = 'task_edited',
  String? projectId = 'project-1',
  String? taskId,
  String? invitationId,
}) => InboxNotification.fromRow({
  'id': id,
  'type': type,
  'title': id,
  'body': 'Body of $id',
  'created_at': '2030-01-01T00:00:00Z',
  'is_read': read,
  'project_id': projectId,
  'task_id': taskId,
  'invitation_id': invitationId,
});

User user(String id) => User(
  id: id,
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '',
);

class TestInbox extends Fake implements NotificationRepository {
  bool projectExists = true;
  @override
  Future<bool> canOpenProject(String id) async => projectExists;

  @override
  Future<bool> canOpenTask(String projectId, String taskId) async => false;
  final listeners = <String, void Function()>{};
  final rows = <String, List<InboxNotification>>{};
  final actions = <String>[];
  Completer<List<InboxNotification>>? pending;
  bool fail = false;
  bool failMarkRead = false;

  @override
  Future<List<InboxNotification>> fetchInbox(String userId) async {
    if (fail) throw StateError('offline');
    return pending?.future ?? List.of(rows[userId] ?? []);
  }

  @override
  Future<void> Function() subscribe(String userId, void Function() refresh) {
    expect(listeners.containsKey(userId), isFalse);
    listeners[userId] = refresh;
    return () async {
      listeners.remove(userId);
    };
  }

  @override
  Future<void> markRead(String id) async {
    actions.add('read $id');
    if (failMarkRead) throw StateError('offline');
    rows['alice'] = [
      for (final row in rows['alice']!)
        row.id == id
            ? item(
                id,
                read: true,
                type: row.type,
                projectId: row.projectId,
                taskId: row.taskId,
                invitationId: row.invitationId,
              )
            : row,
    ];
  }

  @override
  Future<void> delete(String id) async {
    actions.add('delete $id');
    rows['alice']!.removeWhere((row) => row.id == id);
  }
}

class ScreenPushClient extends Fake implements PushClient {
  AuthorizationStatus status = AuthorizationStatus.denied;
  int requests = 0;
  @override
  Stream<String> get registrations => const Stream.empty();
  @override
  Stream<RemoteMessage> get opened => const Stream.empty();
  @override
  Future<RemoteMessage?> initial() async => null;
  @override
  Future<AuthorizationStatus> permission(bool request) async {
    if (request) {
      requests++;
      status = AuthorizationStatus.authorized;
    }
    return status;
  }

  @override
  Future<void> register() async {}
  @override
  Future<void> openSettings() async {}

  @override
  Future<bool> canRequest() async => true;
}

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  tearDown(() => SharedPreferencesAsyncPlatform.instance = null);

  testWidgets('Empty inbox keeps the blue activation button at the bottom', (
    t,
  ) async {
    final sdk = ScreenPushClient();
    final service = PushMessagingService(sdk, (_, _) async {}, () => 'alice');
    addTearDown(service.dispose);
    service.sessionChanged('alice');
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => Stream.value(user('alice'))),
          notificationRepositoryProvider.overrideWithValue(TestInbox()),
          pushServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const NotificationsScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Aktifkan Notifikasi');
    expect(button, findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(
      t.getTopLeft(button).dy,
      greaterThan(t.getTopLeft(find.text('No notifications yet')).dy),
    );
    expect(
      t
          .widget<FilledButton>(button)
          .style!
          .backgroundColor!
          .resolve(<WidgetState>{}),
      AppColors.navy,
    );
    await t.tap(button);
    await t.pumpAndSettle();
    expect(sdk.requests, 1);
    expect(find.text('Aktifkan Notifikasi'), findsNothing);
    expect(find.text('Notifikasi aktif'), findsOneWidget);
  });

  for (final scenario in [
    (type: 'invited', project: 'p42', path: '/join', read: false, fails: false),
    (
      type: 'task_edited',
      project: 'p42',
      path: '/project/p42',
      read: false,
      fails: false,
    ),
    (
      type: 'project_deleted',
      project: 'p42',
      path: '/home',
      read: false,
      fails: false,
    ),
    (
      type: 'member_removed',
      project: 'p42',
      path: '/home',
      read: true,
      fails: false,
    ),
    (
      type: 'task_completed',
      project: null,
      path: '/home',
      read: false,
      fails: false,
    ),
    (
      type: 'task_created',
      project: 'p42',
      path: '/project/p42',
      read: false,
      fails: true,
    ),
  ]) {
    testWidgets('Tap ${scenario.type} opens ${scenario.path}', (t) async {
      final repo = TestInbox()
        ..failMarkRead = scenario.fails
        ..projectExists = scenario.type != 'member_removed';
      repo.rows['alice'] = [
        item(
          'Notice',
          type: scenario.type,
          projectId: scenario.project,
          read: scenario.read,
          taskId: 't1',
          invitationId: 'i1',
        ),
      ];
      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, _) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/join',
            builder: (_, _) => const Scaffold(body: Text('Join')),
          ),
          GoRoute(
            path: '/project/:id',
            builder: (_, state) =>
                Scaffold(body: Text('Project ${state.pathParameters['id']}')),
          ),
          GoRoute(path: '/home', builder: (_, _) => const TaskListScreen()),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith(
              (_) => Stream.value(user('alice')),
            ),
            notificationRepositoryProvider.overrideWithValue(repo),
            projectsProvider.overrideWith((_) async => []),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Notice'));
      await t.pumpAndSettle();
      expect(router.state.uri.path, scenario.path);
      expect(repo.actions, scenario.read ? isEmpty : ['read Notice']);
      final row = repo.rows['alice']!.single;
      expect(row.isRead, !scenario.fails);
      expect(
        (row.type, row.projectId, row.taskId, row.invitationId),
        (scenario.type, scenario.project, 't1', 'i1'),
      );
      if (scenario.path == '/home') {
        expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
      }
      if (scenario.fails) {
        expect(
          find.text('Could not mark notification as read.'),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets(
    'Realtime and inbox actions update the shared list and unread badge',
    (t) async {
      final repo = TestInbox();
      repo.rows['alice'] = [item('First')];
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const TaskListScreen()),
          GoRoute(
            path: '/notifications',
            builder: (_, _) => const NotificationsScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith(
              (_) => Stream.value(user('alice')),
            ),
            notificationRepositoryProvider.overrideWithValue(repo),
            projectsProvider.overrideWith((_) async => []),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Notifications (1 unread)'), findsOneWidget);
      repo.rows['alice']!.insert(0, item('Second'));
      repo.listeners['alice']!();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Notifications (2 unread)'));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Second')).dy,
        lessThan(t.getTopLeft(find.text('First')).dy),
      );
      expect(find.text('Body of Second'), findsOneWidget);
      repo.rows['alice']![1] = item('First', read: true);
      repo.listeners['alice']!();
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.mark_email_unread_outlined), findsOneWidget);
      await t.tap(find.byTooltip('Show menu').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Mark as read'));
      await t.pumpAndSettle();
      expect(repo.actions, ['read Second']);
      expect(find.byIcon(Icons.mark_email_unread_outlined), findsNothing);
      expect(find.byIcon(Icons.drafts_outlined), findsNWidgets(2));
      await t.tap(find.byTooltip('Show menu').first);
      await t.pumpAndSettle();
      expect(find.text('Mark as read'), findsNothing);
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(repo.actions, ['read Second', 'delete Second']);
      expect(find.text('Second'), findsNothing);
      expect(find.text('First'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.byTooltip('Notifications'), findsOneWidget);
      expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(repo.listeners, isEmpty);
    },
  );

  testWidgets(
    'Account switch, late result and logout isolate inboxes and release listeners',
    (t) async {
      final sessions = StreamController<User?>();
      addTearDown(sessions.close);
      final repo = TestInbox();
      repo.rows['alice'] = [item('Alice only')];
      repo.rows['bob'] = [item('Bob only')];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((_) => sessions.stream),
            notificationRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NotificationsScreen()),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      sessions.add(user('alice'));
      await t.pumpAndSettle();
      expect(find.text('Alice only'), findsOneWidget);
      final lateResult = Completer<List<InboxNotification>>();
      repo.pending = lateResult;
      final oldRefresh = repo.listeners['alice']!;
      oldRefresh();
      await t.pump();
      repo.pending = null;
      sessions.add(user('bob'));
      await t.pumpAndSettle();
      expect(repo.listeners.keys, ['bob']);
      oldRefresh();
      lateResult.complete([item('Late Alice')]);
      await t.pumpAndSettle();
      expect(find.text('Bob only'), findsOneWidget);
      expect(find.text('Alice only'), findsNothing);
      expect(find.text('Late Alice'), findsNothing);
      sessions.add(null);
      await t.pumpAndSettle();
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.text('Bob only'), findsNothing);
      expect(repo.listeners, isEmpty);
    },
  );

  testWidgets('Failed load can be retried and shows the empty inbox', (
    t,
  ) async {
    final repo = TestInbox()..fail = true;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => Stream.value(user('alice'))),
          notificationRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Could not load notifications.'), findsOneWidget);
    repo.fail = false;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No notifications yet'), findsOneWidget);
  });
}
