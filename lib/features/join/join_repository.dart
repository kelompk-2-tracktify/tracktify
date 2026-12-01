import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/join/join_models.dart';

class JoinFailure implements Exception {
  final String message;
  JoinFailure(this.message);
  @override
  String toString() => message;
}

class JoinRepository {
  final SupabaseClient _client;
  JoinRepository(this._client);

  Future<List<ProjectInvitation>> fetchInvitations() async {
    final rows = await _run(() async => await _client.rpc('list_my_invitations') as List);
    return rows
        .map((e) => ProjectInvitation(
      id: e['id'] as String,
      projectName: e['project_name'] as String,
      invitedBy: (e['invited_by_name'] as String?) ?? '-',
    ))
        .toList();
  }

  Future<List<PendingJoin>> fetchPending() async {
    final rows = await _run(() async => await _client.rpc('my_pending_requests') as List);
    return rows
        .map((e) => PendingJoin(
      id: e['id'] as String,
      projectName: e['project_name'] as String,
      code: e['invite_code'] as String,
    ))
        .toList();
  }

  Future<void> sendJoinRequest(String code) => _run(
        () => _client.rpc('join_by_code', params: {'p_code': code}),
  );

  Future<void> cancelRequest(String id) => _run(
        () => _client.rpc('cancel_join_request', params: {'p_id': id}),
  );

  Future<void> respondInvitation(String id, {required bool accept}) => _run(
        () => _client.rpc('respond_invitation',
        params: {'p_id': id, 'p_accept': accept}),
  );

  Future<T> _run<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on PostgrestException catch (e) {
      throw JoinFailure(_translate(e.message));
    } catch (_) {
      throw JoinFailure('Tidak bisa terhubung. Periksa koneksi internet.');
    }
  }

  String _translate(String m) {
    if (m.contains('KODE_TIDAK_DITEMUKAN')) return 'Kode tidak ditemukan';
    if (m.contains('SUDAH_ANGGOTA')) return 'Kamu sudah menjadi anggota project ini';
    if (m.contains('REQUEST_SUDAH_ADA')) return 'Request untuk project ini sudah dikirim';
    if (m.contains('UNDANGAN_TIDAK_VALID')) return 'Undangan sudah tidak berlaku';
    if (m.contains('LOGIN_DIBUTUHKAN')) return 'Silakan login terlebih dahulu';
    return 'Terjadi kesalahan, coba lagi';
  }
}

final joinRepositoryProvider = Provider(
      (ref) => JoinRepository(Supabase.instance.client),
);