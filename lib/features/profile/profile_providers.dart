import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProfileData {
  final String name;
  final String email;

  /// Foto profil. Sementara disimpan di memori (hilang saat aplikasi ditutup).
  /// Nanti diganti URL dari Supabase Storage.
  final Uint8List? avatarBytes;

  const ProfileData({
    required this.name,
    required this.email,
    this.avatarBytes,
  });

  /// Inisial dari nama, contoh "Raka Pratama" jadi "RP"
  String get initials {
    final parts =
    name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts[1][0]).toUpperCase();
  }

  ProfileData copyWith({String? name, Uint8List? avatarBytes}) => ProfileData(
    name: name ?? this.name,
    email: email,
    avatarBytes: avatarBytes ?? this.avatarBytes,
  );
}

/// DUMMY. Nanti isi build(), saveName(), dan setAvatar() memanggil
/// profile_repository (tabel profiles dan Storage), layar tidak berubah.
class ProfileNotifier extends Notifier<ProfileData> {
  @override
  ProfileData build() =>
      const ProfileData(name: 'Raka Pratama', email: 'raka@kampus.ac.id');

  void saveName(String name) => state = state.copyWith(name: name.trim());

  void setAvatar(Uint8List bytes) => state = state.copyWith(avatarBytes: bytes);

  void removeAvatar() =>
      state = ProfileData(name: state.name, email: state.email);
}

final profileProvider =
NotifierProvider<ProfileNotifier, ProfileData>(ProfileNotifier.new);