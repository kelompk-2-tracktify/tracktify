// Use the same MaterialLocalizations and ScaffoldMessenger as TracktifyApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import 'notification_providers.dart';
import 'notification_navigation.dart';
import 'push_messaging_service.dart';

enum _Action { markRead, delete }

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(notificationsProvider);
    final service = ref.watch(pushServiceProvider);
    final dateFormat = DateFormat.yMMMd().add_jm();

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      bottomNavigationBar: service == null
          ? null
          : ListenableBuilder(
              listenable: service,
              builder: (context, _) => SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: service.granted == true && !service.syncFailed
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              color: AppColors.navy,
                            ),
                            SizedBox(width: 8),
                            Text('Notifikasi aktif'),
                          ],
                        )
                      : FilledButton.icon(
                          onPressed:
                              service.requesting || service.openingSettings
                              ? null
                              : service.granted == true
                              ? () => service.checkPermission()
                              : service.enableNotifications,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.navy,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: Text(
                            service.granted == true
                                ? 'Coba lagi'
                                : 'Aktifkan Notifikasi',
                          ),
                        ),
                ),
              ),
            ),
      body: Column(
        children: [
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
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notifications_none_rounded,
                              size: 56,
                              color: AppColors.navy.withValues(alpha: 0.55),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'No notifications yet',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.text,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    )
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
