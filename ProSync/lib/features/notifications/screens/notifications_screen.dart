import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:prosync/features/notifications/providers/notification_provider.dart';
import 'package:prosync/features/notifications/models/notification_model.dart';
import 'package:timeago/timeago.dart' as timeago;

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notificationProvider = context.watch<NotificationProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16.0, 16.0, 0, 16.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Notifications', style: theme.textTheme.headlineMedium),
              if (notificationProvider.notifications.isNotEmpty)
                TextButton(
                  onPressed: () {
                    // Maybe show a confirmation dialog
                    notificationProvider.clearAllNotifications();
                  },
                  child: const Text('Clear All'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        StreamBuilder<List<AppNotification>>(
          stream: notificationProvider.getNotifications(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(32.0),
                child: Center(child: Text("No notifications yet.")),
              );
            }
            final notifications = snapshot.data!;
            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: notifications.length,
              itemBuilder: (context, index) {
                final notification = notifications[index];
                return ListTile(
                  onTap: () {
                    if (!notification.isRead) {
                      notificationProvider
                          .markNotificationAsRead(notification.id);
                    }
                  },
                  leading: CircleAvatar(
                    backgroundColor: notification.isRead
                        ? theme.disabledColor.withOpacity(0.1)
                        : theme.colorScheme.primary.withOpacity(0.1),
                    child: Icon(
                      _getIconForType(notification.type),
                      color: notification.isRead
                          ? theme.disabledColor
                          : theme.colorScheme.primary,
                    ),
                  ),
                  title: Text(
                    notification.title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: notification.isRead
                          ? FontWeight.normal
                          : FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    "${notification.body} • ${timeago.format(notification.createdAt.toDate())}",
                    style: theme.textTheme.bodyMedium,
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  IconData _getIconForType(String type) {
    switch (type) {
      case 'squad_invite':
      case 'squad_join':
        return Icons.group;
      case 'task_completed':
        return Icons.task_alt;
      default:
        return Icons.notifications;
    }
  }
}
