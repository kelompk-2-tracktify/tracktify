import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/features/join/join_models.dart';
import 'package:tracktify/features/join/join_repository.dart';
import 'package:tracktify/features/task_list/task_list_providers.dart';

class JoinState {
  final List<ProjectInvitation> invitations;
  final List<PendingJoin> pending;
  const JoinState({this.invitations = const [], this.pending = const []});
}

/// Semua aksi mengembalikan pesan error (String) atau null kalau berhasil.
class JoinNotifier extends Notifier<JoinState> {
  JoinRepository get _repo => ref.read(joinRepositoryProvider);

  @override
  JoinState build() {
    Future.microtask(refresh);
    return const JoinState();
  }

  Future<void> refresh() async {
    try {
      final results = await Future.wait([
        _repo.fetchInvitations(),
        _repo.fetchPending(),
      ]);
      if (!ref.mounted) return;
      state = JoinState(
        invitations: results[0] as List<ProjectInvitation>,
        pending: results[1] as List<PendingJoin>,
      );
    } catch (_) {
      // biarkan state lama; layar tetap tampil
    }
  }

  Future<String?> sendRequest(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return 'Kode tidak boleh kosong';
    return _act(() => _repo.sendJoinRequest(code));
  }

  Future<String?> cancelRequest(String id) =>
      _act(() => _repo.cancelRequest(id));

  Future<String?> acceptInvitation(String id) async {
    final err = await _act(() => _repo.respondInvitation(id, accept: true));
    if (err == null && ref.mounted) ref.invalidate(projectsProvider);
    return err;
  }

  Future<String?> declineInvitation(String id) =>
      _act(() => _repo.respondInvitation(id, accept: false));

  Future<String?> _act(Future<void> Function() action) async {
    try {
      await action();
      await refresh();
      return null;
    } on JoinFailure catch (e) {
      return e.message;
    }
  }
}

final joinProvider =
NotifierProvider.autoDispose<JoinNotifier, JoinState>(JoinNotifier.new);