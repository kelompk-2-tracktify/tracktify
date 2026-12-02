// Use the same MaterialLocalizations and ScaffoldMessenger as TracktifyApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'notification_providers.dart';
import 'notification_navigation.dart';
import 'push_messaging_service.dart';

enum _Action { markRead, delete }

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(notificationsProvider);
    final dateFormat = DateFormat.yMMMd().add_jm();

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: Column(
        children: [
          if (ref.watch(pushServiceProvider) case final service?)
            ListenableBuilder(
              listenable: service,
              builder: (_, _) {
                if (service.granted == true && !service.syncFailed) {
                  return const SizedBox.shrink();
                }

                return ListTile(
                  title: Text(
                    service.syncFailed
                        ? 'Sinkronisasi notifikasi perangkat tertunda.'
                        : 'Terima notifikasi di perangkat ini.',
                  ),
                  subtitle: TextButton(
                    onPressed: service.requesting
                        ? null
                        : () => service.checkPermission(
                            request: service.granted != true,
                          ),
                    child: Text(
                      service.granted == true
                          ? 'Coba lagi'
                          : 'Aktifkan Notifikasi',
                    ),
                  ),
                );
              },
            ),

          Expanded(
            child: inbox.when(
              loading: () => const Center(child: CircularProgressIndicator()),

              error: (_, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load notifications.'),
                    TextButton(
                      onPressed: () => refreshInbox(ref),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),

              data: (items) => items.isEmpty
                  ? const Center(child: Text('No notifications yet'))
                  : ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),

                      itemBuilder: (_, index) {
                        final item = items[index];

                        return ListTile(
                          key: ValueKey(item.id),

                          leading: Icon(
                            item.isRead
                                ? Icons.drafts_outlined
                                : Icons.mark_email_unread_outlined,
                            semanticLabel: item.isRead ? 'Read' : 'Unread',
                          ),

                          title: Text(
                            item.title,
                            style: TextStyle(
                              fontWeight: item.isRead
                                  ? FontWeight.normal
                                  : FontWeight.bold,
                            ),
                          ),

                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.body),
                              Text(
                                dateFormat.format(item.createdAt.toLocal()),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),

                          // Aksi ketika item notifikasi ditekan.
                          onTap: () async {
                            final router = GoRouter.of(context);
                            final navigation = NotificationNavigation(
                              ref.read(notificationRepositoryProvider),
                            );
                            if (!item.isRead) {
                              try {
                                await ref
                                    .read(notificationRepositoryProvider)
                                    .markRead(item.id);

                                if (context.mounted) {
                                  refreshInbox(ref);
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Could not mark notification as read.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            }

                            if (!context.mounted ||
                                ModalRoute.of(context)?.isCurrent != true) {
                              return;
                            }
                            String destination;
                            try {
                              destination = await navigation.destination(item);
                            } catch (_) {
                              destination = '/home';
                            }
                            if (context.mounted &&
                                ModalRoute.of(context)?.isCurrent == true) {
                              navigation.open(router, destination);
                            }
                          },

                          trailing: PopupMenuButton<_Action>(
                            onSelected: (action) async {
                              final repo = ref.read(
                                notificationRepositoryProvider,
                              );

                              try {
                                if (action == _Action.markRead) {
                                  await repo.markRead(item.id);
                                } else {
                                  await repo.delete(item.id);
                                }

                                if (context.mounted) refreshInbox(ref);
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Could not update notification. Please try again.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },

                            itemBuilder: (_) => [
                              if (!item.isRead)
                                const PopupMenuItem(
                                  value: _Action.markRead,
                                  child: Text('Mark as read'),
                                ),
                              const PopupMenuItem(
                                value: _Action.delete,
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
