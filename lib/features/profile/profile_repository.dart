import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/profile/profile_providers.dart';

/// Akses data Profile: tabel profiles dan bucket Storage 'avatars'.
class ProfileRepository {
  final SupabaseClient _db;
  ProfileRepository(this._db);

  String get _uid => _db.auth.currentUser!.id;

  Future<ProfileData> fetch() async {
    final user = _db.auth.currentUser!;
    final row = await _db
        .from('profiles')
        .select('full_name, email, avatar_url')
        .eq('id', user.id)
        .maybeSingle();

    final email = (row?['email'] as String?) ?? user.email ?? '';
    final name = (row?['full_name'] as String?) ?? email.split('@').first;
    return ProfileData(
      name: name,
      email: email,
      avatarUrl: row?['avatar_url'] as String?,
    );
  }

  Future<void> updateName(String name) =>
      _db.from('profiles').update({'full_name': name}).eq('id', _uid);

  /// Mengunggah foto lalu menyimpan URL-nya di profiles.avatar_url.
  /// Path: avatars/<user id>/avatar.<ext>
  Future<String> uploadAvatar(Uint8List bytes, String ext) async {
    final path = '$_uid/avatar.$ext';
    await _db.storage.from('avatars').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(upsert: true, contentType: 'image/$ext'),
    );
    final base = _db.storage.from('avatars').getPublicUrl(path);
    // Parameter v supaya gambar lama tidak tertahan di cache
    final url = '$base?v=${DateTime.now().millisecondsSinceEpoch}';
    await _db.from('profiles').update({'avatar_url': url}).eq('id', _uid);
    return url;
  }

  Future<void> removeAvatar() async {
    final files = await _db.storage.from('avatars').list(path: _uid);
    if (files.isNotEmpty) {
      await _db.storage
          .from('avatars')
          .remove(files.map((f) => '$_uid/${f.name}').toList());
    }
    await _db.from('profiles').update({'avatar_url': null}).eq('id', _uid);
  }
}