import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/profile/profile_repository.dart';

class ProfileData {
  final String name;
  final String email;
  final String? avatarUrl;

  const ProfileData({required this.name, required this.email, this.avatarUrl});

  /// Inisial dari nama, contoh "Raka Pratama" jadi "RP"
  String get initials {
    final parts =
    name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts[1][0]).toUpperCase();
  }

  ProfileData copyWith({String? name, String? avatarUrl, bool clearAvatar = false}) =>
      ProfileData(
        name: name ?? this.name,
        email: email,
        avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      );
}

final profileRepositoryProvider =
Provider((ref) => ProfileRepository(Supabase.instance.client));

/// Semua aksi mengembalikan pesan error (String) atau null kalau berhasil.
class ProfileNotifier extends AsyncNotifier<ProfileData> {
  ProfileRepository get _repo => ref.read(profileRepositoryProvider);

  @override
  Future<ProfileData> build() => _repo.fetch();

  Future<String?> saveName(String name) async {
    final current = state.value;
    try {
      await _repo.updateName(name.trim());
      if (current != null) state = AsyncData(current.copyWith(name: name.trim()));
      return null;
    } on PostgrestException catch (e) {
      return e.message;
    } catch (_) {
      return 'Gagal menyimpan perubahan';
    }
  }

  Future<String?> uploadAvatar(Uint8List bytes, String ext) async {
    final current = state.value;
    try {
      final url = await _repo.uploadAvatar(bytes, ext);
      if (current != null) state = AsyncData(current.copyWith(avatarUrl: url));
      return null;
    } on StorageException catch (e) {
      return e.message;
    } on PostgrestException catch (e) {
      return e.message;
    } catch (_) {
      return 'Gagal mengunggah foto';
    }
  }

  Future<String?> removeAvatar() async {
    final current = state.value;
    try {
      await _repo.removeAvatar();
      if (current != null) state = AsyncData(current.copyWith(clearAvatar: true));
      return null;
    } on StorageException catch (e) {
      return e.message;
    } on PostgrestException catch (e) {
      return e.message;
    } catch (_) {
      return 'Gagal menghapus foto';
    }
  }
}

final profileProvider =
AsyncNotifierProvider<ProfileNotifier, ProfileData>(ProfileNotifier.new);