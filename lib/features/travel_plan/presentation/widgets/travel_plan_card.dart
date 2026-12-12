import 'package:flutter/material.dart';
import '../../data/models/travel_plan_model.dart';

/// 개별 여행 계획 카드 위젯 (홈 화면 및 전체 일정 조회 페이지 공용 - 오버플로우 방지 컴팩트 디자인)
class TravelPlanCard extends StatelessWidget {
  final TravelPlanModel plan;
  final VoidCallback onTap;
  final VoidCallback onFavoriteToggle;
  final VoidCallback onCompleteToggle;
  final VoidCallback onDelete;

  const TravelPlanCard({
    super.key,
    required this.plan,
    required this.onTap,
    required this.onFavoriteToggle,
    required this.onCompleteToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final startDateStr = plan.startDate.toString().substring(0, 10);
    final endDateStr = plan.endDate.toString().substring(0, 10);

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: plan.isFavorite ? 3 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: plan.isFavorite
            ? BorderSide(color: colorScheme.primary.withValues(alpha: 0.5), width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 아이콘 / 즐겨찾기 아바타
              CircleAvatar(
                radius: 22,
                backgroundColor: plan.isCompleted
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.primaryContainer,
                child: Icon(
                  plan.isCompleted
                      ? Icons.done_all_rounded
                      : (plan.isFavorite ? Icons.star_rounded : Icons.flight_takeoff_rounded),
                  color: plan.isCompleted
                      ? colorScheme.onSurfaceVariant
                      : colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),

              // 여행 정보 요약 (Expanded로 남은 공간 유연하게 차지 및 오버플로우 방지)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            plan.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              decoration: plan.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: plan.isCompleted
                                  ? colorScheme.onSurfaceVariant
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (plan.isCompleted) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '완료',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$startDateStr ~ $endDateStr (${plan.durationInDays}일)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (plan.destination != null &&
                        plan.destination!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 11,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              plan.destination!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),

              // 빠른 관리 액션 메뉴 (컴팩트 사이즈로 오버플로우 원천 차단)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        plan.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: plan.isFavorite ? Colors.amber : colorScheme.outline,
                        size: 20,
                      ),
                      tooltip: '즐겨찾기 토글',
                      onPressed: onFavoriteToggle,
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.more_vert_rounded,
                          color: colorScheme.onSurfaceVariant, size: 20),
                      onSelected: (value) {
                        if (value == 'complete') {
                          onCompleteToggle();
                        } else if (value == 'delete') {
                          onDelete();
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'complete',
                          child: Row(
                            children: [
                              Icon(
                                plan.isCompleted
                                    ? Icons.refresh_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 18,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Text(plan.isCompleted ? '진행 중으로 변경' : '완료로 표시'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline_rounded,
                                  size: 18, color: colorScheme.error),
                              const SizedBox(width: 8),
                              Text('삭제하기',
                                  style: TextStyle(color: colorScheme.error)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
