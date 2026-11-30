import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/core/models/project.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/project/project_repository.dart';

final projectsProvider = FutureProvider.autoDispose<List<Project>>((ref) async {
  final repository = ref.watch(projectRepositoryProvider);
  final user = await ref.watch(currentUserProvider.future);
  if (user == null) return const <Project>[];

  // Real-time: muat ulang daftar saat data terkait berubah
  final client = Supabase.instance.client;
  final channel = client.channel('task-list-${user.id}');
  for (final table in ['tasks', 'project_members', 'projects']) {
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: table,
      callback: (_) => ref.invalidateSelf(),
    );
  }
  channel.subscribe();
  ref.onDispose(() => client.removeChannel(channel));

  return repository.fetchMyProjects();
}, retry: (_, _) => null);