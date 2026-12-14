import 'package:flutter/foundation.dart';

import 'schedule_item_model.dart';
import 'travel_plan_model.dart';

enum ScheduleChangeType { added, modified, removed }

/// 원격 일정 문서 1건의 변경 (로컬 쓰기 에코는 제외된 "타인/서버 확정" 변경)
@immutable
class ScheduleChange {
  final ScheduleChangeType type;
  final String id;

  /// removed 인 경우 null
  final ScheduleItemModel? item;

  const ScheduleChange({required this.type, required this.id, this.item});
}

/// schedules 컬렉션 스냅샷 1회분
@immutable
class ScheduleSyncUpdate {
  /// 스냅샷 시점의 전체 일정 (내 미확정 쓰기 포함)
  final List<ScheduleItemModel> items;

  /// pending(로컬 에코)를 제외한 변경분
  final List<ScheduleChange> changes;

  /// true면 서버 연결 전 캐시 스냅샷(오프라인/연결 중)
  final bool isFromCache;

  /// 구독 후 첫 스냅샷 여부 (변경 알림 억제용)
  final bool isFirst;

  /// 서버 기준 첫 전체 스냅샷: 로컬에만 남은 삭제 대상 정리(reconcile)에 사용
  final bool reconcile;

  const ScheduleSyncUpdate({
    required this.items,
    required this.changes,
    required this.isFromCache,
    required this.isFirst,
    required this.reconcile,
  });
}

/// travel_plans/{id} 문서 스냅샷 1회분
@immutable
class PlanSyncUpdate {
  /// 문서가 없으면 null
  final TravelPlanModel? plan;
  final bool isFromCache;

  /// true면 내 로컬 쓰기 에코
  final bool hasPendingWrites;

  /// 멤버에서 제외되었거나 접근 권한을 잃음
  final bool accessLost;

  const PlanSyncUpdate({
    required this.plan,
    this.isFromCache = false,
    this.hasPendingWrites = false,
    this.accessLost = false,
  });
}
