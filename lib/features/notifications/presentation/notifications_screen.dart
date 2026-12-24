import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/notifications/models/app_notification.dart';
import '../../../core/notifications/providers/notification_providers.dart';

/// 앱 우측 상단 알림 목록. 공유 일정을 구성원이 저장(완료)했을 때 쌓인다.
/// push 알림 설정과 무관하게 항상 표시된다.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// 화면에 진입한 시점의 읽음 기준 시각 — 이 화면을 보는 동안 "새 알림" 표시가 사라지지 않게 고정한다.
  DateTime? _readSnapshot;
  bool _snapshotTaken = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final async = ref.watch(notificationsProvider);
    final lastRead = ref.watch(lastReadProvider);

    if (!_snapshotTaken && lastRead != null) {
      _snapshotTaken = true;
      _readSnapshot = lastRead;
      // 목록을 열면 읽음 처리 (배지 제거)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(lastReadProvider.notifier).markAllRead();
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('알림'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '알림을 불러오지 못했습니다.\n네트워크 상태를 확인해 주세요.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
        data: (list) {
          if (list.isEmpty) return const _EmptyState();
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final n = list[i];
              final isNew =
                  _readSnapshot != null && n.createdAt.isAfter(_readSnapshot!);
              return _NotificationTile(notification: n, isNew: isNew);
            },
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.notifications_none_rounded,
              size: 56, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text('새로운 알림이 없습니다.', style: theme.textTheme.bodyLarge),
          const SizedBox(height: 4),
          Text(
            '공유한 여행 일정을 동행자가 저장하면 여기에 표시돼요.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final bool isNew;

  const _NotificationTile({required this.notification, required this.isNew});

  String _relative(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '방금 전';
    if (diff.inMinutes < 60) return '${diff.inMinutes}분 전';
    if (diff.inHours < 24) return '${diff.inHours}시간 전';
    if (diff.inDays < 7) return '${diff.inDays}일 전';
    return '${time.month}월 ${time.day}일';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        child: Icon(Icons.edit_calendar_rounded, color: scheme.primary),
      ),
      title: Text(
        notification.travelTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: isNew ? FontWeight.bold : FontWeight.w600,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(notification.message),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _relative(notification.createdAt),
            style: theme.textTheme.labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (isNew) ...[
            const SizedBox(height: 6),
            Container(
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: scheme.error, shape: BoxShape.circle),
            ),
          ],
        ],
      ),
      onTap: notification.travelId.isEmpty
          ? null
          : () => context
              .push('/travel-plan/edit?travelId=${notification.travelId}'),
    );
  }
}
