import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/join/join_repository.dart';

void main() {
  late JoinRepository repository;
  late List<Map<String, dynamic>> requests;
  String? errorMessage;
  String errorCode = 'P0001';

  setUp(() async {
    requests = [];
    errorMessage = null;
    errorCode = 'P0001';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({
        'path': request.uri.path,
        'body': jsonDecode(body),
      });
      request.response.headers.contentType = ContentType.json;
      if (errorMessage case final message?) {
        request.response.statusCode = 400;
        request.response.write(jsonEncode({
          'code': errorCode,
          'message': message,
          'details': null,
          'hint': null,
        }));
      } else {
        request.response.write('null');
      }
      await request.response.close();
    });
    final client = SupabaseClient('http://127.0.0.1:${server.port}', 'test-key');
    addTearDown(client.dispose);
    repository = JoinRepository(client);
  });

  test('Accept and Decline send the same invitation ID with distinct decisions', () async {
    await repository.respondInvitation('invitation-1', accept: true);
    await repository.respondInvitation('invitation-2', accept: false);
    expect(requests, [
      {
        'path': '/rest/v1/rpc/respond_invitation',
        'body': {'p_id': 'invitation-1', 'p_accept': true},
      },
      {
        'path': '/rest/v1/rpc/respond_invitation',
        'body': {'p_id': 'invitation-2', 'p_accept': false},
      },
    ]);
  });

  test('A trigger authorization failure has a useful safe message', () async {
    errorMessage = 'HANYA_ADMIN';
    await expectLater(
      repository.respondInvitation('invitation-1', accept: true),
      throwsA(isA<JoinFailure>().having(
        (failure) => failure.message,
        'message',
        'Penugasan subtask gagal diproses. Hubungi admin proyek.',
      )),
    );
  });

  test('An unknown database error exposes only its code', () async {
    errorMessage = 'private account details';
    errorCode = '23514';
    await expectLater(
      repository.respondInvitation('invitation-1', accept: true),
      throwsA(isA<JoinFailure>().having(
        (failure) => failure.message,
        'message',
        'Terjadi kesalahan (kode: 23514). Coba lagi atau hubungi admin proyek.',
      )),
    );
  });

  test('A database permission error does not blame the login session', () async {
    errorMessage = 'permission denied for table tasks';
    errorCode = '42501';
    await expectLater(
      repository.respondInvitation('invitation-1', accept: true),
      throwsA(isA<JoinFailure>().having(
        (failure) => failure.message,
        'message',
        'Gagal bergabung karena izin database. Hubungi admin proyek (kode: 42501).',
      )),
    );
  });
}
