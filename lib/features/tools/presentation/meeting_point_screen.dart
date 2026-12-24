import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/algorithm/meeting_point/meeting_point_model.dart';
import '../../../core/algorithm/meeting_point/meeting_point_provider.dart';
import 'meeting_participant_sheet.dart';

/// 중간 집결지 추천: 참여자 입력 -> 계산 -> 집결 경로 지도(확대/축소) 화면으로 이동
class MeetingPointScreen extends ConsumerStatefulWidget {
  const MeetingPointScreen({super.key});

  @override
  ConsumerState<MeetingPointScreen> createState() => _MeetingPointScreenState();
}

class _MeetingPointScreenState extends ConsumerState<MeetingPointScreen> {
  IconData _modeIcon(String mode) {
    switch (mode) {
      case '자동차':
        return Icons.directions_car_rounded;
      case '도보':
        return Icons.directions_walk_rounded;
      case '자전거':
        return Icons.directions_bike_rounded;
      case '버스':
        return Icons.directions_bus_rounded;
      case '지하철':
        return Icons.subway_rounded;
      default:
        return Icons.directions_transit_rounded;
    }
  }

  Future<void> _addParticipant() async {
    final count = ref.read(meetingPointProvider).departures.length;
    final result = await showParticipantSheet(
      context,
      suggestedName: '참여자 ${count + 1}',
    );
    if (result != null && mounted) {
      ref.read(meetingPointProvider.notifier).addDeparture(result);
    }
  }

  Future<void> _editParticipant(DeparturePoint departure) async {
    final result = await showParticipantSheet(context, initial: departure);
    if (result != null && mounted) {
      ref.read(meetingPointProvider.notifier).updateDeparture(result);
    }
  }

  /// 계산 후 성공하면 곧바로 집결 경로 지도 화면으로 이동
  Future<void> _calculateAndShowMap() async {
    await ref.read(meetingPointProvider.notifier).calculate();
    if (!mounted) return;
    final state = ref.read(meetingPointProvider);
    if (state.selectedPoint != null && state.errorMessage == null) {
      context.push('/tools/meeting-point/map');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final state = ref.watch(meetingPointProvider);
    final selected = state.selectedPoint;
    final departures = state.departures;

    return Scaffold(
      appBar: AppBar(
        title: const Text('중간 집결지 추천'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        actions: [
          IconButton(
            tooltip: '초기화',
            onPressed: departures.isEmpty
                ? null
                : () => ref.read(meetingPointProvider.notifier).clear(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 안내
          Text(
            '모이는 사람들의 출발 장소를 추가하면, 모두에게 공평한 집결지를 찾아 지도에 경로로 보여드려요.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),

          // 참여자 목록
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '참여자 (${departures.length}명)',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _addParticipant,
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('추가'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (departures.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          '최소 2명의 출발 장소를 등록해 주세요.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  else
                    for (final departure in departures)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => _editParticipant(departure),
                        leading: CircleAvatar(
                          child: Text(departure.userName.characters.first),
                        ),
                        title: Text(departure.userName),
                        subtitle: Row(
                          children: [
                            Icon(_modeIcon(departure.transportMode), size: 14),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${departure.locationName} · ${departure.transportMode}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          tooltip: '삭제',
                          onPressed: () => ref
                              .read(meetingPointProvider.notifier)
                              .removeDeparture(departure.userId),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: state.isLoading || departures.length < 2
                          ? null
                          : _calculateAndShowMap,
                      icon: state.isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome),
                      label: Text(
                        state.isLoading
                            ? '최적 집결지 계산 중...'
                            : departures.length < 2
                                ? '참여자를 2명 이상 추가해 주세요'
                                : '입력 완료 · 최적 집결지 지도 보기',
                      ),
                    ),
                  ),
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      state.errorMessage!,
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 추천 후보 목록은 집결 경로 지도에서 칩으로 비교하므로 이 화면에서는 표시하지 않는다.
          if (selected != null) ...[
            const SizedBox(height: 12),
            Card(
              color: colorScheme.primaryContainer.withValues(alpha: 0.5),
              child: ListTile(
                leading: const Icon(Icons.map_rounded),
                title: Text(selected.locationName,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '평균 ${selected.averageTravelTimeMinutes.toStringAsFixed(1)}분 · 최장 ${selected.maxTravelTimeMinutes}분',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/tools/meeting-point/map'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
