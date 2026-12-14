import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:moa/core/auth/models/user_model.dart';
import 'package:moa/core/auth/services/auth_service.dart';
import 'package:moa/core/notifications/models/app_notification.dart';
import 'package:moa/features/travel_plan/data/models/schedule_item_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_member_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_plan_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_sync_events.dart';
import 'package:moa/features/travel_plan/data/repositories/firebase_travel_plan_repository.dart';
import 'package:moa/features/travel_plan/data/repositories/sqlite_travel_plan_repository.dart';
import 'package:moa/features/travel_plan/data/repositories/travel_plan_repository.dart';

/// SQLite (로컬 캐시)와 Firebase Firestore (원격) 간의 하이브리드 동기화 Repository
class SyncTravelPlanRepository implements TravelPlanRepository {
  final SqliteTravelPlanRepository localRepository;
  final FirebaseTravelPlanRepository remoteRepository;
  final AuthService authService;

  SyncTravelPlanRepository({
    required this.localRepository,
    required this.remoteRepository,
    required this.authService,
  });

  /// 모든 여행 계획 조회 (로컬 캐시 + Firebase 원격 데이터 스마트 병합 동기화)
  @override
  Future<List<TravelPlanModel>> getAllTravelPlans() async {
    // 1. SQLite 로컬 데이터 로드
    final localPlans = await localRepository.getAllTravelPlans();

    // 2. Firebase 원격 데이터 수집 및 스마트 동기화
    try {
      final remotePlans = await remoteRepository.getAllTravelPlans();
      if (remotePlans.isNotEmpty) {
        // 원격 데이터 로컬 DB에 캐싱
        for (final plan in remotePlans) {
          await localRepository.saveTravelPlan(plan);
        }

        // 로컬 + 원격 데이터 병합 (travelId 기준 중복 제거 및 최신화)
        final Map<String, TravelPlanModel> planMap = {};
        for (final plan in localPlans) {
          planMap[plan.travelId] = plan;
        }
        for (final plan in remotePlans) {
          planMap[plan.travelId] = plan;
        }

        final mergedPlans = planMap.values.toList();
        mergedPlans.sort((a, b) => b.startDate.compareTo(a.startDate));
        return mergedPlans;
      }
    } catch (e) {
      print('Firebase 원격 데이터 동기화 에러: $e');
    }

    return localPlans;
  }

  @override
  Future<List<TravelPlanModel>> getPastTravelPlans() async {
    return await localRepository.getPastTravelPlans();
  }

  @override
  Future<TravelPlanModel?> getTravelPlanById(String travelId) async {
    final localPlan = await localRepository.getTravelPlanById(travelId);
    if (localPlan != null) return localPlan;

    // 로컬에 없을 경우 Firebase에서 가져와 로컬 캐싱
    final remotePlan = await remoteRepository.getTravelPlanById(travelId);
    if (remotePlan != null) {
      await localRepository.saveTravelPlan(remotePlan);
    }
    return remotePlan;
  }

  /// 여행 계획 저장 (SQLite 로컬 선저장 + Firebase 원격 업로드)
  @override
  Future<void> saveTravelPlan(TravelPlanModel plan) async {
    // 로그인한 사용자가 만들거나 처음 저장하는 여행은 현재 uid를 소유자로 기록
    final uid =
        authService.isAccountSignedIn ? authService.currentUser!.uid : null;
    final updatedPlan = plan.copyWith(
      updatedAt: DateTime.now(),
      ownerId: plan.ownerId ?? uid,
    );

    // 1. 로컬 SQLite 즉시 저장
    await localRepository.saveTravelPlan(updatedPlan);

    // 2. Firebase 원격 업로드: Firestore는 오프라인이면 서버 ack까지 Future가 완료되지 않으므로
    //    UI를 막지 않도록 기다리지 않는다(낙관적 업데이트). 실패는 로그만 남긴다.
    unawaited(remoteRepository
        .saveTravelPlan(updatedPlan)
        .catchError((Object e) => print('Firebase 여행 저장 에러: $e')));
  }

  @override
  Future<List<ScheduleItemModel>> getScheduleItems(String travelId) async {
    final localItems = await localRepository.getScheduleItems(travelId);

    try {
      final remoteItems = await remoteRepository.getScheduleItems(travelId);
      if (remoteItems.isNotEmpty) {
        await localRepository.saveScheduleItems(travelId, remoteItems);
        return remoteItems;
      }
    } catch (e) {
      print('Firebase 세부 일정 동기화 에러: $e');
    }

    return localItems;
  }

  @override
  Future<void> saveScheduleItems(
      String travelId, List<ScheduleItemModel> items) async {
    // 1. 로컬 저장
    await localRepository.saveScheduleItems(travelId, items);

    // 2. 원격 업로드 (일괄 덮어쓰기: 신규 여행/복사 등 단독 소유 데이터 전용)
    unawaited(remoteRepository.saveScheduleItems(travelId, items).catchError(
        (Object e) => print('Firebase 세부 일정 원격 업로드 에러: $e')));
  }

  /// 항목 단위 쓰기: 로컬 SQLite 즉시 반영 후 원격에는 해당 문서만 기록해
  /// 동시 편집 중인 다른 멤버의 항목이 지워지지 않게 한다.
  @override
  Future<void> upsertScheduleItem(String travelId, ScheduleItemModel item) async {
    await localRepository.upsertScheduleItem(travelId, item);
    unawaited(remoteRepository.upsertScheduleItem(travelId, item).catchError(
        (Object e) => print('Firebase 일정 저장 에러: $e')));
  }

  @override
  Future<void> deleteScheduleItem(String travelId, String itemId) async {
    await localRepository.deleteScheduleItem(travelId, itemId);
    unawaited(remoteRepository.deleteScheduleItem(travelId, itemId).catchError(
        (Object e) => print('Firebase 일정 삭제 에러: $e')));
  }

  // ───────────────── 실시간 구독 + 로컬 병합 ─────────────────

  /// 계정 로그인 + 원격에 존재하는(공유된) 여행만 구독한다.
  /// 로컬 전용 여행이 "원격 삭제"로 오판되어 지워지는 것을 방지한다.
  Future<bool> _canWatch(String travelId) async {
    if (!authService.isAccountSignedIn) return false;
    return remoteRepository.canWatch(travelId);
  }

  /// 여행 메타 실시간 구독. 타인/서버 확정 변경을 로컬 SQLite에 병합한 뒤 그대로 전달한다.
  @override
  Stream<PlanSyncUpdate> watchTravelPlan(String travelId) async* {
    if (!await _canWatch(travelId)) return;
    await for (final update in remoteRepository.watchTravelPlan(travelId)) {
      final plan = update.plan;
      if (plan != null && !update.hasPendingWrites) {
        try {
          await localRepository.saveTravelPlan(plan);
        } catch (e) {
          print('여행 실시간 병합 에러: $e');
        }
      }
      yield update;
    }
  }

  /// 일정 실시간 구독. 변경분(added/modified/removed)을 diff로 SQLite에 업서트/삭제하고,
  /// 서버 기준 첦 스냅샷에서는 오프라인 중 삭제된 항목을 정리(reconcile)한다.
  @override
  Stream<ScheduleSyncUpdate> watchScheduleItems(String travelId) async* {
    if (!await _canWatch(travelId)) return;
    await for (final update in remoteRepository.watchScheduleItems(travelId)) {
      try {
        await localRepository.mergeRemoteSchedule(
          travelId,
          upserts: [
            for (final c in update.changes)
              if (c.type != ScheduleChangeType.removed && c.item != null) c.item!,
          ],
          deleteIds: [
            for (final c in update.changes)
              if (c.type == ScheduleChangeType.removed) c.id,
          ],
          retainOnlyIds:
              update.reconcile ? update.items.map((i) => i.id).toSet() : null,
        );
      } catch (e) {
        print('일정 실시간 병합 에러: $e');
      }
      yield update;
    }
  }

  /// 멤버 목록 실시간 구독 (로컬 캐시를 먼저 내보낸다)
  Stream<List<TravelMemberModel>> watchMembers(String travelId) async* {
    yield await localRepository.getMembers(travelId);
    if (!await _canWatch(travelId)) return;
    await for (final members in remoteRepository.watchMembers(travelId)) {
      if (members.isEmpty) continue;
      try {
        await localRepository.replaceMembers(travelId, members);
      } catch (_) {}
      yield members;
    }
  }

  /// 소유자(또는 로컬 전용 여행)는 완전 삭제, 참여 멤버(EDITOR)는 '나가기'로 처리해
  /// 다른 멤버의 여행 데이터가 지워지지 않도록 한다.
  @override
  Future<void> deleteTravelPlan(String travelId) async {
    final plan = await localRepository.getTravelPlanById(travelId);
    final uid = authService.isAccountSignedIn ? authService.currentUser!.uid : null;
    final isForeignPlan =
        plan?.ownerId != null && plan!.ownerId != uid;

    await localRepository.deleteTravelPlan(travelId);
    try {
      if (isForeignPlan) {
        if (uid != null) await remoteRepository.leaveTravelPlan(travelId, uid);
      } else {
        await remoteRepository.deleteTravelPlan(travelId);
      }
    } catch (_) {}
  }

  // ───────────────── 공유 / 초대 코드 ─────────────────

  /// 공유된 여행의 "일정 저장 완료" 이벤트를 기록한다(인앱 알림 + push 트리거).
  /// 비로그인 / 로컬 전용 여행 / 혼자 쓰는 여행이면 조용히 무시한다.
  Future<void> publishSaveEvent(
      String travelId, ScheduleSaveSummary summary) async {
    if (summary.isEmpty) return;
    if (!authService.isAccountSignedIn) return;
    final plan = await localRepository.getTravelPlanById(travelId);
    // 공유(초대 코드 발급/참여)된 여행만 대상
    if (plan == null || plan.inviteCode == null || plan.inviteCode!.isEmpty) {
      return;
    }
    final user = await authService.getCurrentAccountUser();
    if (user == null) return;
    try {
      await remoteRepository.publishScheduleSavedEvent(
        travelId: travelId,
        actorId: user.userId,
        actorName: user.nickname.isNotEmpty ? user.nickname : '동행자',
        added: summary.added,
        updated: summary.updated,
        removed: summary.removed,
      );
    } catch (e) {
      print('일정 저장 이벤트 발행 에러: $e');
    }
  }

  Future<UserModel> _requireAccountUser() async {
    final user = await authService.getCurrentAccountUser();
    if (user == null) {
      throw const TravelShareException(
        'Google 계정 로그인이 필요합니다.',
        requiresLogin: true,
      );
    }
    return user;
  }

  /// 초대 코드 정규화: 공유 링크/초대 메시지 전체를 붙여넣어도 코드만 추출한다.
  /// 유효하지 않으면 null.
  static String? extractInviteCode(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final fromLink =
        RegExp(r'[?&]code=([A-Za-z0-9]+)').firstMatch(text)?.group(1);
    final raw = fromLink ?? text.replaceAll(RegExp(r'[\s-]'), '');
    final code = raw.toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{6,8}$').hasMatch(code)) return null;
    return code;
  }

  /// 소유자가 처음 공유할 때: 원격 업로드 + owner_id/invite_code/OWNER 멤버 등록.
  /// 이미 코드가 있으면 그대로 반환한다. 실패 시 [TravelShareException].
  Future<TravelPlanModel> shareTravelPlan(String travelId) async {
    final user = await _requireAccountUser();
    final plan = await localRepository.getTravelPlanById(travelId);
    if (plan == null) {
      throw const TravelShareException('여행 계획을 찾을 수 없습니다.');
    }

    final hasCode = plan.inviteCode != null && plan.inviteCode!.isNotEmpty;
    if (plan.ownerId != null && plan.ownerId != user.userId) {
      if (hasCode) return plan; // 참여 멤버는 코드 조회만 가능
      throw const TravelShareException('소유자만 초대 코드를 발급할 수 있습니다.');
    }
    if (hasCode && plan.ownerId == user.userId) return plan;

    final items = await localRepository.getScheduleItems(travelId);
    final String code;
    try {
      code = await remoteRepository.issueInviteCode(
        plan: plan,
        items: items,
        owner: user,
      );
    } on TravelShareException {
      rethrow;
    } on FirebaseException catch (e) {
      throw TravelShareException(
          e.code == 'permission-denied'
              ? '공유 권한이 없습니다. 본인이 만든 여행인지 확인해 주세요.'
              : '네트워크 오류로 초대 코드를 발급하지 못했습니다. (${e.code})');
    }

    final shared = plan.copyWith(
      ownerId: user.userId,
      inviteCode: code,
      updatedAt: DateTime.now(),
    );
    await localRepository.saveTravelPlan(shared);
    await localRepository.replaceMembers(travelId, [
      TravelMemberModel(
        planId: travelId,
        userId: user.userId,
        role: TravelMemberRole.owner,
        joinedAt: DateTime.now(),
        nickname: user.nickname,
        email: user.email,
        profileImageUrl: user.profileImageUrl,
      ),
    ]);
    return shared;
  }

  /// 초대 코드(또는 공유 링크 문자열)로 EDITOR 권한 공동 참여.
  /// 성공 시 여행/일정/멤버가 로컬 SQLite에 병합된다.
  Future<JoinTravelResult> joinTravelPlanByInviteCode(String input) async {
    final user = await _requireAccountUser();
    final code = extractInviteCode(input);
    if (code == null) {
      throw const TravelShareException('초대 코드 형식이 올바르지 않습니다. 영문 대문자+숫자 8자리를 입력해 주세요.');
    }

    final RemoteJoinResult remote;
    try {
      remote = await remoteRepository.joinByInviteCode(code: code, user: user);
    } on TravelShareException {
      rethrow;
    } on FirebaseException catch (e) {
      throw TravelShareException(
          e.code == 'permission-denied'
              ? '참여 권한이 없습니다. 초대 코드를 다시 확인해 주세요.'
              : '네트워크 오류로 참여하지 못했습니다. (${e.code})');
    }

    // 로컬 캐시 병합: 여행(FK 부모) -> 일정 -> 멤버 순
    await localRepository.saveTravelPlan(remote.plan);
    await localRepository.saveScheduleItems(remote.plan.travelId, remote.items);
    await localRepository.replaceMembers(remote.plan.travelId, remote.members);

    return JoinTravelResult(
      travelId: remote.plan.travelId,
      title: remote.plan.title,
      alreadyMember: remote.alreadyMember,
    );
  }

  /// 멤버 목록: 원격 우선, 실패(오프라인 등) 시 로컬 캐시
  Future<List<TravelMemberModel>> getMembers(String travelId) async {
    try {
      final remote = await remoteRepository.getMembers(travelId);
      if (remote.isNotEmpty) {
        await localRepository.replaceMembers(travelId, remote);
        return remote;
      }
    } catch (e) {
      print('Firebase 멤버 조회 에러: $e');
    }
    return localRepository.getMembers(travelId);
  }

  /// 백그라운드 원격 <-> 로컬 데이터 동기화 (메타데이터 및 세부 타임테이블 동시 백업)
  Future<void> _syncWithRemoteInBackground() async {
    try {
      final remotePlans = await remoteRepository.getAllTravelPlans();
      for (final plan in remotePlans) {
        await localRepository.saveTravelPlan(plan);
        final remoteItems =
            await remoteRepository.getScheduleItems(plan.travelId);
        if (remoteItems.isNotEmpty) {
          await localRepository.saveScheduleItems(plan.travelId, remoteItems);
        }
      }
    } catch (_) {}
  }
}
