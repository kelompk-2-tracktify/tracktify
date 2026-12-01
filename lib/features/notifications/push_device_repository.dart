import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Only the hash of this installation proof is kept by the server. A FID
// alone must never authorize transferring someone else's device.
class PushDeviceRepository {
  PushDeviceRepository(this.client);
  final SupabaseClient client;
  final _storage = SharedPreferencesAsync();

  // Called serially by the messaging service. Reserve the revision on disk
  // before sending: a delayed HTTP request cannot undo a newer account change.
  Future<void> sync(String userId, String? fid) async {
    if (client.auth.currentUser?.id != userId) return;
    var proof = await _storage.getString('push.installation');
    if (proof == null) {
      final random = Random.secure();
      proof = base64Url.encode(List.generate(32, (_) => random.nextInt(256)));
      await _storage.setString('push.installation', proof);
    }
    final revision = (await _storage.getInt('push.revision') ?? 0) + 1;
    await _storage.setInt('push.revision', revision);
    await send(userId, fid, proof, revision);
  }

  Future<void> send(
    String userId,
    String? fid,
    String proof,
    int revision,
  ) async {
    if (client.auth.currentUser?.id != userId) return;
    await client
        .rpc(
          'sync_push_device',
          params: {
            'p_user': userId,
            'p_fid': fid,
            'p_proof': proof,
            'p_revision': revision,
          },
        )
        .timeout(const Duration(seconds: 8));
  }
}
