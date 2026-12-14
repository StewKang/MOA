import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moa/core/auth/providers/auth_provider.dart';
import 'package:moa/core/database/app_database.dart';
import 'package:moa/core/notifications/models/app_notification.dart';
import 'package:moa/features/travel_plan/data/models/schedule_item_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_plan_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_sync_events.dart';
import 'package:moa/features/travel_plan/data/repositories/firebase_travel_plan_repository.dart';
import 'package:moa/features/travel_plan/data/repositories/sqlite_travel_plan_repository.dart';
import 'package:moa/features/travel_plan/data/repositories/sync_travel_plan_repository.dart';
import 'package:moa/features/travel_plan/data/repositories/travel_plan_repository.dart';
import 'package:moa/core/algorithm/meeting_point/meeting_point_model.dart';

/// 일정 카드의 2D 타임테이블 레이아웃 계산 정보
class ItemLayoutInfo {
  final int columnIndex; // 0, 1, 2 중 하나
  final int totalColumns; // 해당 위치에서 겹치는 최대 열 개수 (1, 2, 3)

  const ItemLayoutInfo({
    required this.columnIndex,
    required this.totalColumns,
  });
}

/// 실시간 동기화 연결 상태
enum SyncStatus {
  /// 구독 없음 (로컬 전용 여행 또는 미로그인)
  idle,

  /// 서버와 실시간 동기화 중
  live,

  /// 오프라인/연결 중 (로컬 캡시 기준으로 편집, 재연결 시 자동 병합)
  offline,
}

/// 여행 계획 상태 클래스
@immutable
class TravelPlanState {
  final TravelPlanModel? currentPlan;
  final List<ScheduleItemModel> items;
  final bool isLoading;
  final String? errorMessage;
  final List<TravelPlanModel> pastPlans;
  final List<TravelPlanModel> allPlans; // 전체 저장된 여행 계획 목록

  // ── 실시간 공동 편집 상태 ──
  final SyncStatus syncStatus;

  /// 일회성 안내 메시지. noticeSeq가 증가할 때마다 UI가 1회 표시한다.
  final int noticeSeq;
  final String? noticeMessage;

  /// 원격에서 여행이 삭제되었거나 멤버 권한을 잃었음
  final bool remoteDeleted;

  /// 편집 중(다이얼로그/드래그)에 다른 멤버의 변경이 도착해 보류 중인 일정 id
  final Set<String> conflictItemIds;

  const TravelPlanState({
    this.currentPlan,
    this.items = const [],
    this.isLoading = false,
    this.errorMessage,
    this.pastPlans = const [],
    this.allPlans = const [],
    this.syncStatus = SyncStatus.idle,
    this.noticeSeq = 0,
    this.noticeMessage,
    this.remoteDeleted = false,
    this.conflictItemIds = const {},
  });

  TravelPlanState copyWith({
    TravelPlanModel? currentPlan,
    List<ScheduleItemModel>? items,
    bool? isLoading,
    String? errorMessage,
    List<TravelPlanModel>? pastPlans,
    List<TravelPlanModel>? allPlans,
    SyncStatus? syncStatus,
    int? noticeSeq,
    String? noticeMessage,
    bool? remoteDeleted,
    Set<String>? conflictItemIds,
  }) {
    return TravelPlanState(
      currentPlan: currentPlan ?? this.currentPlan,
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      pastPlans: pastPlans ?? this.pastPlans,
      allPlans: allPlans ?? this.allPlans,
      syncStatus: syncStatus ?? this.syncStatus,
      noticeSeq: noticeSeq ?? this.noticeSeq,
      noticeMessage: noticeMessage ?? this.noticeMessage,
      remoteDeleted: remoteDeleted ?? this.remoteDeleted,
      conflictItemIds: conflictItemIds ?? this.conflictItemIds,
    );
  }
}

/// 여행 계획 Notifier
class TravelPlanNotifier extends StateNotifier<TravelPlanState> {
  final TravelPlanRepository _repository;

  /// 동시간대 최대 표시 열 수 (3개 제한 위반 데이터도 안전하게 렌더링)
  static const int maxVisibleColumns = 3;

  /// "완료" 시 공유 일정의 다른 구성원에게 알릴 이벤트를 발행하는 콜백 (미공유/비로그인이면 아무 일도 하지 않음)
  final Future<void> Function(String travelId, ScheduleSaveSummary summary)?
      _publishSaveEvent;

  TravelPlanNotifier(
    this._repository, {
    Future<void> Function(String travelId, ScheduleSaveSummary summary)?
        publishSaveEvent,
  })  : _publishSaveEvent = publishSaveEvent,
        super(const TravelPlanState()) {
    init();
  }

  // ───────────────── 알림용 편집 세션 카운터 ─────────────────
  // 편집 화면에 머무는 동안 내가 바꾼 항목 id들 (항목마다 알림을 보내지 않고 "완료" 시 1회만 발행)
  final Set<String> _sessAdded = {};
  final Set<String> _sessUpdated = {};
  final Set<String> _sessRemoved = {};

  void _resetSession() {
    _sessAdded.clear();
    _sessUpdated.clear();
    _sessRemoved.clear();
  }

  /// 편집 완료: 실제 변경이 있었을 때만 이벤트(인앱 알림 + push)를 1회 발행한다.
  /// 알림 발행 실패는 저장 흐름을 막지 않는다.
  Future<void> completeEditing() async {
    final travelId = state.currentPlan?.travelId;
    final summary = ScheduleSaveSummary(
      added: _sessAdded.length,
      updated: _sessUpdated.length,
      removed: _sessRemoved.length,
    );
    _resetSession();
    if (travelId == null || summary.isEmpty) return;
    try {
      await _publishSaveEvent?.call(travelId, summary);
    } catch (e) {
      print('일정 저장 알림 발행 실패: $e');
    }
  }

  // ───────────────── 실시간 공동 편집 ─────────────────

  StreamSubscription<PlanSyncUpdate>? _planSub;
  StreamSubscription<ScheduleSyncUpdate>? _itemsSub;
  String? _watchingTravelId;
  bool _planFirst = true;

  /// 편집 다이얼로그/드래그로 보호 중인 일정 id (원격 변경을 보류한다)
  final Set<String> _locked = {};

  /// 보호 기간 동안 사용자가 실제로 수정/삭제한 일정 (저장 시 내 변경 우선)
  final Set<String> _lockedDirty = {};

  /// 보류된 원격 변경 (null = 원격 삭제)
  final Map<String, ScheduleItemModel?> _deferred = {};

  /// 최근 내가 쓴 항목 (첦 서버 스냅샷 reconcile 에서 오삭제 방지)
  final Map<String, DateTime> _recentLocalWrites = {};

  void _notice(String message, {Set<String>? conflicts, SyncStatus? status}) {
    state = state.copyWith(
      noticeSeq: state.noticeSeq + 1,
      noticeMessage: message,
      conflictItemIds: conflicts,
      syncStatus: status,
    );
  }

  /// 해당 여행의 메타/일정 실시간 구독 시작. 같은 id면 무시, 다른 id면 이전 구독을 정리한다.
  /// (로컬 전용 여행/미로그인은 Repository가 빈 스트림을 반환해 idle 유지)
  void startWatching(String travelId) {
    if (_watchingTravelId == travelId) return;
    stopWatching();
    _watchingTravelId = travelId;
    _planFirst = true;
    _resetSession();
    state = state.copyWith(
      syncStatus: SyncStatus.idle,
      remoteDeleted: false,
      conflictItemIds: const {},
    );

    _planSub = _repository.watchTravelPlan(travelId).listen(
          _onPlanUpdate,
          onError: (Object e) => print('여행 구독 오류: $e'),
        );
    _itemsSub = _repository.watchScheduleItems(travelId).listen(
          _onItemsUpdate,
          onError: (Object e) => print('일정 구독 오류: $e'),
        );
  }

  /// 구독 해제. 화면 dispose 에서 호출되므로 state 를 건드리지 않는다.
  void stopWatching() {
    _planSub?.cancel();
    _itemsSub?.cancel();
    _planSub = null;
    _itemsSub = null;
    _watchingTravelId = null;
    _resetSession();
    _locked.clear();
    _lockedDirty.clear();
    _deferred.clear();
  }

  @override
  void dispose() {
    stopWatching();
    super.dispose();
  }

  bool _sameItem(ScheduleItemModel a, ScheduleItemModel b) =>
      mapEquals(a.toJson(), b.toJson());

  bool _samePlan(TravelPlanModel a, TravelPlanModel b) {
    final am = a.toSqliteMap()..remove('updated_at');
    final bm = b.toSqliteMap()..remove('updated_at');
    return mapEquals(am, bm);
  }

  void _onPlanUpdate(PlanSyncUpdate u) {
    final travelId = _watchingTravelId;
    if (travelId == null) return;
    final first = _planFirst;
    _planFirst = false;

    if (u.accessLost || (u.plan == null && !u.isFromCache)) {
      // 소유자가 삭제했거나 내가 멤버에서 제외됨: 로컬 캐시도 정리하고 UI에 알린다.
      state = state.copyWith(remoteDeleted: true);
      _repository
          .deleteTravelPlan(travelId)
          .then((_) => loadAllPlans())
          .catchError((Object _) {});
      return;
    }

    final status = u.isFromCache ? SyncStatus.offline : SyncStatus.live;
    final plan = u.plan;
    final current = state.currentPlan;

    // 내 로컬 쓰기 에코는 이미 낙관적으로 반영되어 있으므로 건너뛴다.
    if (plan == null ||
        u.hasPendingWrites ||
        current == null ||
        current.travelId != plan.travelId) {
      state = state.copyWith(syncStatus: status);
      return;
    }

    if (_samePlan(current, plan)) {
      state = state.copyWith(syncStatus: status);
      return;
    }

    state = state.copyWith(currentPlan: plan, syncStatus: status);
    if (!first) {
      _notice('동행자가 여행 정보를 업데이트했습니다');
    }
    loadAllPlans();
  }

  void _onItemsUpdate(ScheduleSyncUpdate u) {
    final travelId = _watchingTravelId;
    if (travelId == null || state.currentPlan?.travelId != travelId) {
      return;
    }

    final items = List<ScheduleItemModel>.of(state.items);
    final conflicts = Set<String>.of(state.conflictItemIds);
    var remoteChanged = 0;
    var newConflict = false;

    // 1) 변경분 반영 (로컬 에코는 Repository 에서 이미 제외됨)
    for (final change in u.changes) {
      final id = change.id;
      final idx = items.indexWhere((i) => i.id == id);
      final removed = change.type == ScheduleChangeType.removed;

      if (removed ? idx < 0 : (idx >= 0 && _sameItem(items[idx], change.item!))) {
        continue; // 이미 같은 상태 (내 쓰기의 서버 확정 등)
      }

      if (_locked.contains(id)) {
        // 편집/드래그 중인 카드는 덮어쓰지 않고 보류
        _deferred[id] = removed ? null : change.item;
        if (conflicts.add(id)) newConflict = true;
        continue;
      }

      if (removed) {
        items.removeAt(idx);
      } else if (idx >= 0) {
        items[idx] = change.item!;
      } else {
        items.add(change.item!);
      }
      remoteChanged++;
    }

    // 2) 서버 기준 첦 스냅샷: 오프라인 동안 원격에서 삭제된 항목 정리
    if (u.reconcile) {
      final remoteIds = u.items.map((i) => i.id).toSet();
      final now = DateTime.now();
      _recentLocalWrites
          .removeWhere((_, t) => now.difference(t).inSeconds > 10);
      final before = items.length;
      items.removeWhere((i) =>
          !remoteIds.contains(i.id) &&
          !_locked.contains(i.id) &&
          !_recentLocalWrites.containsKey(i.id));
      remoteChanged += before - items.length;
    }

    var message = '동행자가 일정을 업데이트했습니다';
    if (_hasOverlapOverflow(items)) {
      message += ' · 동시간대 일정이 3개를 초과했습니다';
    }
    final status = u.isFromCache ? SyncStatus.offline : SyncStatus.live;

    if (remoteChanged > 0) {
      state = state.copyWith(items: items, syncStatus: status);
    } else {
      state = state.copyWith(syncStatus: status);
    }

    if (newConflict) {
      _notice('편집 중인 일정이 동행자에 의해 변경되었습니다. 저장하면 내 변경이 적용됩니다.',
          conflicts: conflicts);
    } else if (!u.isFirst && remoteChanged > 0) {
      _notice(message);
    }
  }

  /// 동시간대 일정이 3개를 초과하는 슬롯이 있는지 (동시 편집 충돌 감지용)
  bool _hasOverlapOverflow(List<ScheduleItemModel> items) {
    final counts = <String, int>{};
    for (final item in items) {
      final start = item.startSlotIndex < 0 ? 0 : item.startSlotIndex;
      final end = item.endSlotIndex > 48 ? 48 : item.endSlotIndex;
      for (var s = start; s < end; s++) {
        final key = '${item.date.year}-${item.date.month}-${item.date.day}#$s';
        final c = (counts[key] ?? 0) + 1;
        if (c > maxVisibleColumns) return true;
        counts[key] = c;
      }
    }
    return false;
  }

  /// 일정 카드 편집 시작(다이얼로그 오픈/드래그 시작): 원격 변경을 보류한다.
  void lockItem(String itemId) {
    _locked.add(itemId);
  }

  /// 편집 종료. 내가 수정했으면 내 변경 우선, 아니면 보류했던 원격 변경을 적용한다.
  void unlockItem(String itemId) {
    _locked.remove(itemId);
    final dirty = _lockedDirty.remove(itemId);
    final hadDeferred = _deferred.containsKey(itemId);
    final remote = _deferred.remove(itemId);
    if (!hadDeferred) return;

    final conflicts = Set<String>.of(state.conflictItemIds)..remove(itemId);
    if (dirty) {
      _notice('동행자의 변경 대신 내 수정사항이 적용되었습니다', conflicts: conflicts);
      return;
    }

    final items = List<ScheduleItemModel>.of(state.items);
    final idx = items.indexWhere((i) => i.id == itemId);
    if (remote == null) {
      if (idx >= 0) items.removeAt(idx);
    } else if (idx >= 0) {
      items[idx] = remote;
    } else {
      items.add(remote);
    }
    state = state.copyWith(items: items, conflictItemIds: conflicts);
    _notice('편집 중이던 일정이 동행자에 의해 변경되어 최신 내용으로 갱신했습니다');
  }

  /// 초기 데이터 로드 (전체 일정 및 과거 일정 조회)
  Future<void> init() async {
    await loadAllPlans();
    await loadPastPlans();
  }

  /// 전체 저장된 여행 일정 목록 불러오기
  Future<void> loadAllPlans() async {
    try {
      final plans = await _repository.getAllTravelPlans();
      state = state.copyWith(allPlans: plans);
    } catch (e) {
      state = state.copyWith(errorMessage: '전체 일정을 불러오는데 실패했습니다: $e');
    }
  }

  /// 과거 여행 일정 목록 불러오기
  Future<void> loadPastPlans() async {
    try {
      final plans = await _repository.getPastTravelPlans();
      state = state.copyWith(pastPlans: plans);
    } catch (e) {
      state = state.copyWith(errorMessage: '과거 일정을 불러오는데 실패했습니다: $e');
    }
  }

  /// 공유(초대 코드 발급)/참여 이후 로컬에 병합된 최신 상태를 메모리 상태에 반영한다.
  /// (오래된 currentPlan이 저장되어 초대 코드가 지워지는 것을 방지)
  Future<void> refreshAfterShare(String travelId) async {
    if (state.currentPlan?.travelId == travelId) {
      final plan = await _repository.getTravelPlanById(travelId);
      if (plan != null) state = state.copyWith(currentPlan: plan);
    }
    await loadAllPlans();
  }

  /// 새 여행 계획 초기화 및 생성
  Future<String> initNewPlan({
    required String title,
    required DateTime startDate,
    required DateTime endDate,
    String? destination,
  }) async {
    final travelId = 'plan_${DateTime.now().millisecondsSinceEpoch}';
    final newPlan = TravelPlanModel(
      travelId: travelId,
      title: title,
      startDate: startDate,
      endDate: endDate,
      destination: destination,
    );

    await _repository.saveTravelPlan(newPlan);
    await _repository.saveScheduleItems(travelId, []);

    state = state.copyWith(
      currentPlan: newPlan,
      items: [],
    );

    await loadAllPlans();
    return travelId;
  }

  /// 기존 여행 계획 불러오기
  Future<void> loadPlan(String travelId) async {
    state = state.copyWith(isLoading: true);
    try {
      final plan = await _repository.getTravelPlanById(travelId);
      final items = await _repository.getScheduleItems(travelId);
      state = state.copyWith(
        currentPlan: plan,
        items: items,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '여행 계획을 불러오지 못했습니다.',
      );
    }
  }

  /// 과거 여행 일정을 복사하여 새로운 여행 계획 생성
  Future<void> importPastPlan({
    required TravelPlanModel pastPlan,
    required String newTitle,
    required DateTime newStartDate,
    required DateTime newEndDate,
  }) async {
    final travelId = 'plan_${DateTime.now().millisecondsSinceEpoch}';
    final newPlan = TravelPlanModel(
      travelId: travelId,
      title: newTitle,
      startDate: newStartDate,
      endDate: newEndDate,
      destination: pastPlan.destination,
    );

    // 과거 일정 아이템 가져오기
    final pastItems = await _repository.getScheduleItems(pastPlan.travelId);

    // 과거 일정의 상대 날짜를 신규 날짜 범위로 매핑
    final List<ScheduleItemModel> copiedItems = [];
    final newDurationDays = newPlan.durationInDays;

    for (final item in pastItems) {
      final dayOffset = item.date.difference(pastPlan.startDate).inDays;
      if (dayOffset >= 0 && dayOffset < newDurationDays) {
        final targetDate = newStartDate.add(Duration(days: dayOffset));
        copiedItems.add(
          item.copyWith(
            id: 'item_${DateTime.now().microsecondsSinceEpoch}_${copiedItems.length}',
            travelId: travelId,
            date: DateTime(targetDate.year, targetDate.month, targetDate.day),
          ),
        );
      }
    }

    await _repository.saveTravelPlan(newPlan);
    await _repository.saveScheduleItems(travelId, copiedItems);

    state = state.copyWith(
      currentPlan: newPlan,
      items: copiedItems,
    );

    await loadAllPlans();
  }

  /// 여행 계획 메타데이터 업데이트 (즐겨찾기, 완료 등)
  Future<void> updatePlanMetadata(TravelPlanModel updatedPlan) async {
    await _repository.saveTravelPlan(updatedPlan);
    if (state.currentPlan?.travelId == updatedPlan.travelId) {
      state = state.copyWith(currentPlan: updatedPlan);
    }
    await loadAllPlans();
    await loadPastPlans();
  }

  /// 특정 여행 계획 완전 삭제
  Future<void> deletePlan(String travelId) async {
    await _repository.deleteTravelPlan(travelId);
    if (state.currentPlan?.travelId == travelId) {
      state = state.copyWith(currentPlan: null, items: []);
    }
    await loadAllPlans();
    await loadPastPlans();
  }

  /// 특정 슬롯 구간에 동시간대 3개 초과 겹침이 발생하는지 검증
  bool _canPlaceItem(ScheduleItemModel candidateItem) {
    final sameDateItems = state.items.where((item) {
      return item.id != candidateItem.id &&
          _isSameDate(item.date, candidateItem.date);
    }).toList();

    for (int slot = candidateItem.startSlotIndex;
        slot < candidateItem.endSlotIndex;
        slot++) {
      int count = 0;
      for (final existing in sameDateItems) {
        if (slot >= existing.startSlotIndex && slot < existing.endSlotIndex) {
          count++;
        }
      }

      if (count >= 3) {
        return false;
      }
    }
    return true;
  }

  /// 일정 추가 또는 수정 (3개 겹침 제한 검증)
  bool addOrUpdateItem(ScheduleItemModel item) {
    if (state.currentPlan == null) return false;

    if (!_canPlaceItem(item)) {
      return false;
    }

    final currentItems = List<ScheduleItemModel>.from(state.items);
    final existingIndex = currentItems.indexWhere((i) => i.id == item.id);

    if (existingIndex >= 0) {
      currentItems[existingIndex] = item;
    } else {
      currentItems.add(item);
    }

    state = state.copyWith(items: currentItems);

    // 항목 단위 쓰기(로컬 즉시 + 원격 비동기). 다른 멤버의 항목을 건드리지 않는다.
    _recentLocalWrites[item.id] = DateTime.now();
    if (_locked.contains(item.id)) _lockedDirty.add(item.id);
    if (existingIndex >= 0) {
      if (!_sessAdded.contains(item.id)) _sessUpdated.add(item.id);
    } else {
      _sessAdded.add(item.id);
      _sessRemoved.remove(item.id);
    }
    _repository.upsertScheduleItem(state.currentPlan!.travelId, item);
    return true;
  }

  /// 일정 위치 이동 (날짜 및 시간 슬롯 변경)
  bool moveItem(String itemId, DateTime newDate, int newStartSlotIndex) {
    final index = state.items.indexWhere((item) => item.id == itemId);
    if (index == -1) return false;

    final targetItem = state.items[index];
    final updatedItem = targetItem.copyWith(
      date: DateTime(newDate.year, newDate.month, newDate.day),
      startSlotIndex: newStartSlotIndex,
    );

    return addOrUpdateItem(updatedItem);
  }


  /// 선택한 중간 집결지를 선택한 여행의 첫째 날 일정으로 저장한다.
  /// SQLite 로컬 저장이 완료된 뒤에만 성공으로 반환한다.
  ///
  /// [date]/[startSlotIndex]를 지정하면 그 시간에 등록하고(겹침 3개 초과 시 예외),
  /// 지정하지 않으면 첫째 날 09:00부터 빈 시간대를 자동 배정한다.
  Future<void> saveMeetingPointToSchedule({
    required String travelId,
    required RecommendedMeetingPoint point,
    DateTime? date,
    int? startSlotIndex,
    int durationSlots = 2,
  }) async {
    if (travelId.trim().isEmpty) {
      throw ArgumentError('저장할 여행 일정을 선택해 주세요.');
    }
    if (point.locationName.trim().isEmpty ||
        !point.latitude.isFinite ||
        !point.longitude.isFinite ||
        point.latitude < -90 ||
        point.latitude > 90 ||
        point.longitude < -180 ||
        point.longitude > 180) {
      throw ArgumentError('집결지 이름 또는 좌표가 올바르지 않습니다.');
    }

    final plan = await _repository.getTravelPlanById(travelId);
    if (plan == null) {
      throw StateError('선택한 여행 일정을 찾을 수 없습니다.');
    }

    final existingItems = await _repository.getScheduleItems(travelId);
    final base = date ?? plan.startDate;
    final scheduleDate = DateTime(base.year, base.month, base.day);
    if (startSlotIndex != null &&
        (startSlotIndex < 0 ||
            durationSlots < 1 ||
            startSlotIndex + durationSlots > 48)) {
      throw ArgumentError('시작 시간이 올바르지 않습니다.');
    }

    // 동일한 집결지를 같은 여행 일정에 중복 등록하지 않는다.
    final alreadyExists = existingItems.any((item) =>
        item.category == 'custom' &&
        item.title == '중간 집결지: ${point.locationName}' &&
        item.date.year == scheduleDate.year &&
        item.date.month == scheduleDate.month &&
        item.date.day == scheduleDate.day);
    if (alreadyExists) {
      throw StateError('이 집결지는 이미 해당 여행 일정에 추가되어 있습니다.');
    }

    // 09:00부터 30분 단위로 확인한다. 집결지 일정은 기본 1시간이다.
    bool hasRoom(int startSlot) {
      for (var slot = startSlot; slot < startSlot + durationSlots; slot++) {
        final overlaps = existingItems.where((item) {
          final sameDate = item.date.year == scheduleDate.year &&
              item.date.month == scheduleDate.month &&
              item.date.day == scheduleDate.day;
          return sameDate &&
              slot >= item.startSlotIndex &&
              slot < item.endSlotIndex;
        }).length;
        // 기존 타임테이블의 최대 겹침 개수는 3개이므로 새 항목은 2개 이하일 때 추가.
        if (overlaps >= 3) return false;
      }
      return true;
    }

    int? selectedSlot;
    if (startSlotIndex != null) {
      // 사용자가 지정한 시간: 겹침 3개 제한을 지키지 못하면 실패 처리
      if (!hasRoom(startSlotIndex)) {
        throw StateError('선택한 시간에는 이미 일정이 3개 겹쳐 있어 추가할 수 없습니다. 다른 시간을 선택해 주세요.');
      }
      selectedSlot = startSlotIndex;
    } else {
      for (var slot = 18; slot <= 48 - durationSlots; slot++) {
        if (hasRoom(slot)) {
          selectedSlot = slot;
          break;
        }
      }
      if (selectedSlot == null) {
        for (var slot = 0; slot <= 17; slot++) {
          if (hasRoom(slot)) {
            selectedSlot = slot;
            break;
          }
        }
      }
      if (selectedSlot == null) {
        throw StateError('이 날에 집결지를 추가할 수 있는 시간대가 없습니다.');
      }
    }

    final participantSummary = point.participantTimes
        .map((item) => '${item.userName}: ${item.travelTimeMinutes}분')
        .join(', ');

    final scheduleItem = ScheduleItemModel(
      id: 'meeting_point_${DateTime.now().microsecondsSinceEpoch}',
      travelId: travelId,
      date: scheduleDate,
      startSlotIndex: selectedSlot,
      durationSlots: durationSlots,
      category: 'custom',
      title: '중간 집결지: ${point.locationName}',
      location: point.address.isNotEmpty ? point.address : point.locationName,
      latitude: point.latitude,
      longitude: point.longitude,
      memo: '중간 집결지 추천 결과\n'
          '평균 이동시간: ${point.averageTravelTimeMinutes.toStringAsFixed(1)}분\n'
          '최장 이동시간: ${point.maxTravelTimeMinutes}분\n'
          '참여자별 이동시간: $participantSummary',
    );

    final updatedItems = List<ScheduleItemModel>.from(existingItems)
      ..add(scheduleItem);

    // 항목 단위 저장: SQLite 로컬 저장이 먼저 완료되고 원격에는 새 문서만 기록된다.
    _recentLocalWrites[scheduleItem.id] = DateTime.now();
    await _repository.upsertScheduleItem(travelId, scheduleItem);

    // 현재 화면에서 같은 여행을 보고 있다면 메모리 상태도 동기화한다.
    if (state.currentPlan?.travelId == travelId) {
      state = state.copyWith(items: updatedItems);
    }

    // 집결지 추가는 편집 화면을 거치지 않으므로 저장 즉시 1회 알린다.
    try {
      await _publishSaveEvent
          ?.call(travelId, const ScheduleSaveSummary(added: 1));
    } catch (e) {
      print('집결지 추가 알림 발행 실패: $e');
    }
  }

  /// 일정 삭제
  void deleteItem(String itemId) {
    if (state.currentPlan == null) return;

    final currentItems = state.items.where((i) => i.id != itemId).toList();
    state = state.copyWith(items: currentItems);
    _recentLocalWrites.remove(itemId);
    if (_locked.contains(itemId)) _lockedDirty.add(itemId);
    // 이번 편집에서 만든 항목을 지운 경우는 순변화 없음
    if (!_sessAdded.remove(itemId)) {
      _sessUpdated.remove(itemId);
      _sessRemoved.add(itemId);
    }
    _repository.deleteScheduleItem(state.currentPlan!.travelId, itemId);
  }

  /// 특정 날짜의 일정 카드들에 대한 2D 나란히 보기(Side-by-side) 열 및 너비 분할 계산
  Map<String, ItemLayoutInfo> getItemLayoutPositions(DateTime date) {
    // 원격(타인 작성) 데이터가 손상되어 슬롯 범위를 벗어나면 레이아웃 계산에서 제외한다(RangeError 방지).
    final dayItems = state.items
        .where((item) =>
            _isSameDate(item.date, date) &&
            item.startSlotIndex >= 0 &&
            item.startSlotIndex < 48 &&
            item.durationSlots > 0)
        .toList();

    dayItems.sort((a, b) {
      final slotComp = a.startSlotIndex.compareTo(b.startSlotIndex);
      if (slotComp != 0) return slotComp;
      return b.durationSlots.compareTo(a.durationSlots);
    });

    final Map<String, int> columnMap = {};
    final Map<String, int> maxConcurrentMap = {};

    final List<List<ScheduleItemModel>> slotOccupancy = List.generate(48, (_) => []);
    for (final item in dayItems) {
      for (int s = item.startSlotIndex; s < item.endSlotIndex && s < 48; s++) {
        slotOccupancy[s].add(item);
      }
    }

    for (final item in dayItems) {
      final usedColumns = <int>{};
      for (int s = item.startSlotIndex; s < item.endSlotIndex && s < 48; s++) {
        for (final other in slotOccupancy[s]) {
          if (other.id != item.id && columnMap.containsKey(other.id)) {
            usedColumns.add(columnMap[other.id]!);
          }
        }
      }

      int col = 0;
      while (usedColumns.contains(col)) {
        col++;
      }
      columnMap[item.id] = col;
    }

    for (final item in dayItems) {
      int maxOverlap = 1;
      for (int s = item.startSlotIndex; s < item.endSlotIndex && s < 48; s++) {
        if (slotOccupancy[s].length > maxOverlap) {
          maxOverlap = slotOccupancy[s].length;
        }
      }
      maxConcurrentMap[item.id] = maxOverlap;
    }

    for (final item in dayItems) {
      for (int s = item.startSlotIndex; s < item.endSlotIndex && s < 48; s++) {
        for (final other in slotOccupancy[s]) {
          final groupMax = maxConcurrentMap[item.id]! > maxConcurrentMap[other.id]!
              ? maxConcurrentMap[item.id]!
              : maxConcurrentMap[other.id]!;
          maxConcurrentMap[item.id] = groupMax;
          maxConcurrentMap[other.id] = groupMax;
        }
      }
    }

    final Map<String, ItemLayoutInfo> result = {};
    for (final item in dayItems) {
      // 동시 편집으로 원격에 4개 이상 겹치는 경우도 최대 3열로 제한해
      // 카드 폭이 0에 가깝게 줄어들거나 레이아웃이 깨지지 않도록 한다(초과 카드는 겹쳐 표시).
      final col = (columnMap[item.id] ?? 0).clamp(0, maxVisibleColumns - 1);
      final total = (maxConcurrentMap[item.id] ?? 1).clamp(1, maxVisibleColumns);
      result[item.id] = ItemLayoutInfo(
        columnIndex: col,
        totalColumns: total < col + 1 ? col + 1 : total,
      );
    }

    return result;
  }

  bool _isSameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

/// Provider 생성 - SQLite(로컬 캐시) + Firebase(원격) 하이브리드 동기화 저장소 주입
final syncTravelPlanRepositoryProvider =
    Provider<SyncTravelPlanRepository>((ref) {
  final localRepo = SqliteTravelPlanRepository(AppDatabase.instance);
  final remoteRepo = FirebaseTravelPlanRepository();
  return SyncTravelPlanRepository(
    localRepository: localRepo,
    remoteRepository: remoteRepo,
    authService: ref.watch(authServiceProvider),
  );
});

final travelPlanRepositoryProvider = Provider<TravelPlanRepository>((ref) {
  return ref.watch(syncTravelPlanRepositoryProvider);
});

final travelPlanProvider =
    StateNotifierProvider<TravelPlanNotifier, TravelPlanState>((ref) {
  final repository = ref.watch(travelPlanRepositoryProvider);
  final sync = ref.watch(syncTravelPlanRepositoryProvider);
  return TravelPlanNotifier(
    repository,
    publishSaveEvent: sync.publishSaveEvent,
  );
});
