import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Model tampilan untuk daftar anggota. Dummy dulu, nanti dipetakan dari
/// project_members dan profiles. Sengaja di folder join/, bukan core/models/.
class MemberRow {
  final String userId;
  final String name;
  final String email;
  final bool isAdmin;
  const MemberRow({
    required this.userId,
    required this.name,
    required this.email,
    this.isAdmin = false,
  });
}

class RequestRow {
  final String id;
  final String userId;
  final String name;
  final String email;
  final String code;
  const RequestRow({
    required this.id,
    required this.userId,
    required this.name,
    required this.email,
    required this.code,
  });
}

class ProjectPeople {
  final List<MemberRow> members;
  final List<RequestRow> requests;
  const ProjectPeople({this.members = const [], this.requests = const []});
}

/// DUMMY: id pengguna yang sedang login. Nanti dari Supabase auth.
const dummyCurrentUserId = 'u1';

/// Satu sumber data untuk dua widget, karena Approve menambah anggota.
/// Nanti isi method diganti memanggil join_repository (project_members dan
/// join_requests), kedua widget tidak perlu diubah.
class ProjectPeopleNotifier extends Notifier<ProjectPeople> {
  ProjectPeopleNotifier(this.projectId);
  final String projectId;

  @override
  ProjectPeople build() => const ProjectPeople(
    members: [
      MemberRow(
          userId: 'u1',
          name: 'Raka Pratama',
          email: 'raka@kampus.ac.id',
          isAdmin: true),
      MemberRow(
          userId: 'u2', name: 'Siti Aulia', email: 'siti@kampus.ac.id'),
      MemberRow(
          userId: 'u3', name: 'Dimas Wijaya', email: 'dimas@kampus.ac.id'),
    ],
    requests: [
      RequestRow(
          id: 'r1',
          userId: 'u4',
          name: 'Budi Santoso',
          email: 'budi@kampus.ac.id',
          code: 'KLP-89A'),
    ],
  );

  void removeMember(String userId) {
    state = ProjectPeople(
      members: state.members.where((m) => m.userId != userId).toList(),
      requests: state.requests,
    );
  }

  /// Approve: hapus dari request, tambah ke anggota.
  void approve(String requestId) {
    final req = state.requests.firstWhere((r) => r.id == requestId);
    state = ProjectPeople(
      members: [
        ...state.members,
        MemberRow(userId: req.userId, name: req.name, email: req.email),
      ],
      requests: state.requests.where((r) => r.id != requestId).toList(),
    );
  }

  void decline(String requestId) {
    state = ProjectPeople(
      members: state.members,
      requests: state.requests.where((r) => r.id != requestId).toList(),
    );
  }
}

final projectPeopleProvider = NotifierProvider.family<ProjectPeopleNotifier,
    ProjectPeople, String>(ProjectPeopleNotifier.new);