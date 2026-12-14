import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/travel_plan_provider.dart';
import '../providers/travel_share_provider.dart';

/// 편집 화면 AppBar 하단의 얇은 바: 실시간 동기화 상태 배지 + 참여 멤버 아바타/인원수.
/// (AppBar actions 영역이 좁아 오버플로우가 나지 않도록 별도 행으로 분리)
class CollabStatusBar extends ConsumerWidget implements PreferredSizeWidget {
  final String travelId;

  const CollabStatusBar({super.key, required this.travelId});

  @override
  Size get preferredSize => const Size.fromHeight(34);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final status = ref.watch(travelPlanProvider.select((s) => s.syncStatus));
    final members = ref.watch(travelMembersProvider(travelId)).asData?.value ??
        const [];

    final (label, color, icon) = switch (status) {
      SyncStatus.live => ('실시간 동기화 중', Colors.green, Icons.sync_rounded),
      SyncStatus.offline =>
        ('오프라인 모드', colorScheme.error, Icons.cloud_off_rounded),
      SyncStatus.idle =>
        ('내 기기에 저장 중', colorScheme.onSurfaceVariant, Icons.phone_android_rounded),
    };

    const maxAvatars = 4;
    final shown = members.take(maxAvatars).toList();

    return SizedBox(
      height: 34,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const Spacer(),
            if (members.isNotEmpty) ...[
              SizedBox(
                height: 24,
                width: 24.0 + (shown.length - 1) * 16,
                child: Stack(
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      Positioned(
                        left: i * 16.0,
                        child: Tooltip(
                          message:
                              '${shown[i].displayName} (${shown[i].isOwner ? 'OWNER' : 'EDITOR'})',
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: colorScheme.surface,
                            child: CircleAvatar(
                              radius: 10.5,
                              backgroundColor: colorScheme.primaryContainer,
                              backgroundImage:
                                  shown[i].profileImageUrl != null
                                      ? NetworkImage(shown[i].profileImageUrl!)
                                      : null,
                              child: shown[i].profileImageUrl == null
                                  ? Text(
                                      shown[i].displayName.characters.first,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: colorScheme.onPrimaryContainer,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${members.length}명 참여',
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
