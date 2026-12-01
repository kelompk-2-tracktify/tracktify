import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/features/auth/auth_repository.dart';

import 'notification_repository.dart';

final notificationRepositoryProvider = Provider(
  (ref) => NotificationRepository(Supabase.instance.client),
);

final _userInboxProvider = FutureProvider.autoDispose
    .family<List<InboxNotification>, String>((ref, userId) {
      final changes = ref.watch(_inboxChangesProvider(userId));
      final subscription = changes.listen((_) => ref.invalidateSelf());
      ref.onDispose(() => unawaited(subscription.cancel()));
      return ref.watch(notificationRepositoryProvider).fetchInbox(userId);
    }, retry: (_, _) => null);

final _inboxChangesProvider = Provider.autoDispose.family<Stream<void>, String>(
  (ref, userId) {
    final changes = StreamController<void>.broadcast();
    ref.onDispose(() => unawaited(changes.close()));
    void refresh() {
      if (!changes.isClosed) changes.add(null);
    }

    final unsubscribe = ref
        .watch(notificationRepositoryProvider)
        .subscribe(userId, refresh);
    ref.onDispose(() => unawaited(unsubscribe()));
    final lifecycle = AppLifecycleListener(onResume: refresh);
    ref.onDispose(lifecycle.dispose);
    return changes.stream;
  },
);

final notificationsProvider =
    Provider.autoDispose<AsyncValue<List<InboxNotification>>>((ref) {
      final user = ref.watch(currentUserProvider);
      return user.when(
        loading: () => const AsyncLoading(),
        error: (error, stack) => AsyncError(error, stack),
        data: (user) {
          if (user == null) return const AsyncData([]);
          return ref.watch(_userInboxProvider(user.id));
        },
      );
    });

void refreshInbox(WidgetRef ref) {
  final session = ref.read(currentUserProvider);
  if (session.hasError) {
    ref.invalidate(currentUserProvider);
    return;
  }
  final user = session.value;
  if (user != null) ref.invalidate(_userInboxProvider(user.id));
}
