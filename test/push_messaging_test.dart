import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
// Use the same Material types as TracktifyApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/notifications/push_device_repository.dart';
import 'package:tracktify/features/notifications/push_messaging_service.dart';
import 'package:tracktify/features/notifications/notification_repository.dart';

class EmptyInbox extends Fake implements NotificationRepository {
  @override
  Future<InboxNotification?> fetchById(String id, String userId) async => null;
}

class TestMessaging extends Fake implements PushClient {
  final fids = StreamController<String>.broadcast(sync: true);
  final taps = StreamController<RemoteMessage>.broadcast(sync: true);
  RemoteMessage? launch;
  bool allowed = true;
  String fid = 'install-one';
  int requests = 0;
  int registrationsCount = 0;

  @override
  Stream<String> get registrations => fids.stream;

  @override
  Stream<RemoteMessage> get opened => taps.stream;

  @override
  Future<RemoteMessage?> initial() async => launch;

  @override
  Future<bool> permission(bool request) async {
    if (request) requests++;
    return allowed;
  }

  @override
  Future<void> register() async {
    expect(fids.hasListener, isTrue);
    registrationsCount++;
    fids.add(fid);
  }
}

void main() {
  test(
    'Firebase failure and unsupported platforms leave push disabled',
    () async {
      expect(
        await initializePush(
          android: false,
          initialize: () => fail('unexpected initialization'),
        ),
        isNull,
      );
      expect(
        await initializePush(
          android: true,
          initialize: () async => throw StateError('unavailable'),
        ),
        isNull,
      );
      expect(
        await initializePush(android: true, initialize: () async {}),
        isA<PushClient>(),
      );
    },
  );

  testWidgets(
    'Restored session, denied then granted permission, rotation and logout',
    (t) async {
      final sdk = TestMessaging()..allowed = false;
      final writes = <(String, String?)>[];
      final service = PushMessagingService(
        sdk,
        (user, fid) async => writes.add((user, fid)),
        () => 'alice',
      );

      service.sessionChanged('alice');
      await t.pump();
      expect(service.granted, isFalse);
      expect(sdk.requests, 0);
      expect(sdk.registrationsCount, 0);

      await service.checkPermission(request: true);
      expect(service.granted, isFalse);

      sdk.allowed = true;
      await service.checkPermission(request: true);
      await t.pump();

      sdk.fids.add(sdk.fid);
      sdk.fids.add('rotated');
      await t.pump();
      expect(writes.where((w) => w.$2 != null), [
        ('alice', 'install-one'),
        ('alice', 'rotated'),
      ]);

      await service.beforeLogout();
      expect(writes.last, ('alice', null));
      service.sessionChanged(null);
      service.dispose();
      expect(sdk.fids.hasListener || sdk.taps.hasListener, isFalse);
    },
  );

  testWidgets('Old response cannot replace a new session registration', (
    t,
  ) async {
    final sdk = TestMessaging();
    final old = Completer<void>();
    var active = 'alice';
    final writes = <String>[];

    final service = PushMessagingService(sdk, (user, fid) async {
      writes.add(user);
      if (user == 'alice') await old.future;
    }, () => active);

    service.sessionChanged(active);
    await service.checkPermission();
    await t.pump();
    expect(sdk.registrationsCount, 1);
    expect(writes, ['alice']);

    active = 'bob';
    service.sessionChanged(active);
    await service.checkPermission();
    await t.pump();
    expect(sdk.registrationsCount, 2);
    expect(writes, ['alice']);

    old.completeError(StateError('late'));
    await t.pump();
    await t.pump();

    expect(writes, ['alice', 'bob']);
    expect(service.syncFailed, isFalse);
    service.dispose();
  });

  testWidgets(
    'Cold start and background tap share one protected inbox with normal Back',
    (t) async {
      const first = RemoteMessage(data: {'notification_id': 'n1'});
      final sdk = TestMessaging()..launch = first;
      String? active;
      final service = PushMessagingService(sdk, (_, _) async {}, () => active);
      final router = GoRouter(
        initialLocation: '/landing',
        routes: [
          for (final path in ['/landing', '/home', '/notifications'])
            GoRoute(
              path: path,
              builder: (_, _) => Scaffold(body: Text(path)),
            ),
        ],
      );

      await t.pumpWidget(
        PushNavigation(
          service: service,
          router: router,
          repository: EmptyInbox(),
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('/landing'), findsOneWidget);

      active = 'alice';
      service.sessionChanged(active);
      router.go('/home');
      await t.pumpAndSettle();
      expect(find.text('/notifications'), findsOneWidget);

      sdk.taps.add(first);
      sdk.taps.add(const RemoteMessage(data: {'notification_id': 'n2'}));
      await t.pumpAndSettle();
      router.pop();
      await t.pumpAndSettle();
      expect(find.text('/home'), findsOneWidget);

      sdk.taps.add(const RemoteMessage(data: {'notification_id': 'n3'}));
      await t.pumpAndSettle();
      expect(find.text('/notifications'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      service.dispose();
      router.dispose();
    },
  );

  test('Device RPC uses the active session for registration, refresh and deletion and propagates failure', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = null;
    });

    final bodies = <Map<String, dynamic>>[];
    final mockHttp = MockClient((request) async {
      expect(request.url.path, '/rest/v1/rpc/sync_push_device');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      bodies.add(body);

      if (body['p_revision'] == 4) {
        return Response(
          '{"message":"denied","code":"42501","details":null,"hint":null}',
          403,
          headers: {'content-type': 'application/json'},
          request: request, // tambahkan
        );
      }
      return Response(
        'null',
        200,
        headers: {'content-type': 'application/json'},
        request: request, // tambahkan
      );
    });

    final client = SupabaseClient(
      'http://127.0.0.1:54321',
      'test',
      httpClient: mockHttp,
    );
    addTearDown(client.dispose);

    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'local-session',
        'token_type': 'bearer',
        'refresh_token': 'local',
        'user': {'id': 'alice'},
      }),
    );

    final repo = PushDeviceRepository(client);
    await repo.send('bob', 'fid', 'local', 1);
    await repo.send('alice', 'fid', 'local', 1);
    await repo.send('alice', 'fid', 'local', 2);
    await repo.send('alice', null, 'local', 3);
    await expectLater(
      repo.send('alice', 'fid', 'local', 4),
      throwsA(isA<PostgrestException>()),
    );

    expect(bodies.map((b) => b['p_user']).toSet(), {'alice'});
    expect(bodies.map((b) => b['p_fid']), ['fid', 'fid', null, 'fid']);
    expect(bodies.map((b) => b['p_revision']), [1, 2, 3, 4]);
  });
}
