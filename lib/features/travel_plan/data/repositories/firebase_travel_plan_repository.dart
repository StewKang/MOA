import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:moa/core/auth/models/user_model.dart';
import 'package:moa/features/travel_plan/data/models/schedule_item_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_member_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_plan_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_sync_events.dart';
import 'package:moa/features/travel_plan/data/repositories/travel_plan_repository.dart';

/// 원격에서 초대 코드로 참여한 결과 (여행 메타 + 일정 + 멤버)
class RemoteJoinResult {
  final TravelPlanModel plan;
  final List<ScheduleItemModel> items;
  final List<TravelMemberModel> members;
  final bool alreadyMember;

  const RemoteJoinResult({
    required this.plan,
    required this.items,
    required this.members,
    required this.alreadyMember,
  });
}

/// Firebase Firestore 기반 원격 저장소 Repository 구현체
///
/// 문서 구조
/// - travel_plans/{travelId}  : 메타 + ownerId, inviteCode, memberIds[]
/// - travel_plans/{travelId}/schedules/{itemId}
/// - travel_plans/{travelId}/members/{uid} : role(OWNER|EDITOR), joinedAt
/// - invite_codes/{CODE}      : { planId, ownerId } (코드 유일성 보장 + 비멤버 조회용 인덱스)
class FirebaseTravelPlanRepository implements TravelPlanRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FirebaseTravelPlanRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  static const String _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const int inviteCodeLength = 8;

  /// Firestore 컬렉션 레퍼런스
  CollectionReference<Map<String, dynamic>> get _plansCollection =>
      _firestore.collection('travel_plans');

  CollectionReference<Map<String, dynamic>> get _inviteCodes =>
      _firestore.collection('invite_codes');

  TravelPlanModel _planFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = Map<String, dynamic>.from(doc.data()!);
    data['travelId'] = doc.id;
    return TravelPlanModel.fromJson(data);
  }

  /// 로그인한 사용자가 소유했거나 참여 중인 여행만 조회한다. 미로그인이면 빈 목록.
  @override
  Future<List<TravelPlanModel>> getAllTravelPlans() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return [];
    try {
      final results = await Future.wait([
        _plansCollection.where('memberIds', arrayContains: uid).get(),
        _plansCollection.where('ownerId', isEqualTo: uid).get(),
      ]);

      final map = <String, TravelPlanModel>{};
      for (final snapshot in results) {
        for (final doc in snapshot.docs) {
          map[doc.id] = _planFromDoc(doc);
        }
      }
      final plans = map.values.toList()
        ..sort((a, b) => b.startDate.compareTo(a.startDate));
      return plans;
    } catch (e, stackTrace) {
      print('Firebase getAllTravelPlans 에러: $e\n$stackTrace');
      return [];
    }
  }

  @override
  Future<List<TravelPlanModel>> getPastTravelPlans() async {
    final all = await getAllTravelPlans();
    return all.where((p) => p.isCompleted).toList();
  }

  @override
  Future<TravelPlanModel?> getTravelPlanById(String travelId) async {
    try {
      final doc = await _plansCollection.doc(travelId).get();
      if (!doc.exists || doc.data() == null) return null;
      return _planFromDoc(doc);
    } catch (e) {
      return null;
    }
  }

  @override
  Future<void> saveTravelPlan(TravelPlanModel plan) async {
    final docRef = _plansCollection.doc(plan.travelId);
    final json = plan.toJson();
    json['updatedAt'] = FieldValue.serverTimestamp();

    // 오래된 로컬 사본이 원격의 소유자/초대 코드를 null로 덮어쓰지 않도록 제거
    json.removeWhere(
        (k, v) => (k == 'ownerId' || k == 'inviteCode') && v == null);

    // 소유자는 항상 memberIds에 포함 (arrayUnion은 이미 있으면 변경 없음)
    if (plan.ownerId != null) {
      json['memberIds'] = FieldValue.arrayUnion([plan.ownerId]);
    }

    await docRef.set(json, SetOptions(merge: true));
  }

  @override
  Future<List<ScheduleItemModel>> getScheduleItems(String travelId) async {
    try {
      final snapshot =
          await _plansCollection.doc(travelId).collection('schedules').get();

      final items = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        data['travelId'] = travelId;
        return ScheduleItemModel.fromJson(data);
      }).toList();

      // Firestore 복합 인덱스(Composite Index) 요구 에러를 방지하기 위해 클라이언트 정렬
      items.sort((a, b) {
        final dateComp = a.date.compareTo(b.date);
        if (dateComp != 0) return dateComp;
        return a.startSlotIndex.compareTo(b.startSlotIndex);
      });

      return items;
    } catch (e, stackTrace) {
      print('Firebase getScheduleItems 조회 실패: $e\n$stackTrace');
      return [];
    }
  }

  @override
  Future<void> saveScheduleItems(
      String travelId, List<ScheduleItemModel> items) async {
    final batch = _firestore.batch();
    final schedulesRef =
        _plansCollection.doc(travelId).collection('schedules');

    // 1. 기존 일정을 일괄 삭제 후 재등록 (덮어쓰기 동기화)
    final existingSnapshot = await schedulesRef.get();
    for (final doc in existingSnapshot.docs) {
      batch.delete(doc.reference);
    }

    // 2. 신규 일정 배치 등록
    for (final item in items) {
      final itemDocRef = schedulesRef.doc(item.id);
      batch.set(itemDocRef, item.toJson());
    }

    await batch.commit();
  }

  // ───────────────── 항목 단위 쓰기 ─────────────────

  CollectionReference<Map<String, dynamic>> _schedules(String travelId) =>
      _plansCollection.doc(travelId).collection('schedules');

  @override
  Future<void> upsertScheduleItem(String travelId, ScheduleItemModel item) {
    return _schedules(travelId).doc(item.id).set(item.toJson());
  }

  @override
  Future<void> deleteScheduleItem(String travelId, String itemId) {
    return _schedules(travelId).doc(itemId).delete();
  }

  // ───────────────── 실시간 구독 ─────────────────

  /// 여행 문서가 원격에 존재하고 내가 읽을 수 있는지. 일시적 네트워크 오류는 true로 간주한다.
  Future<bool> canWatch(String travelId) async {
    try {
      final doc = await _plansCollection.doc(travelId).get();
      return doc.exists;
    } on FirebaseException catch (e) {
      return e.code == 'unavailable';
    } catch (_) {
      return false;
    }
  }

  /// travel_plans/{id} 실시간 구독. 메타데이터 변화도 받아 오프라인↔온라인 전환을 감지한다.
  @override
  Stream<PlanSyncUpdate> watchTravelPlan(String travelId) async* {
    try {
      await for (final snap in _plansCollection
          .doc(travelId)
          .snapshots(includeMetadataChanges: true)) {
        final plan =
            (snap.exists && snap.data() != null) ? _planFromDoc(snap) : null;
        yield PlanSyncUpdate(
          plan: plan,
          isFromCache: snap.metadata.isFromCache,
          hasPendingWrites: snap.metadata.hasPendingWrites,
        );
      }
    } on FirebaseException catch (e) {
      // 멤버에서 제외되면 규칙상 읽기가 거부되어 스트림이 에러로 종료된다.
      if (e.code == 'permission-denied') {
        yield const PlanSyncUpdate(plan: null, accessLost: true);
      }
    }
  }

  /// schedules 실시간 구독. 로컬 쓰기 에코(hasPendingWrites)는 changes 에서 제외한다.
  @override
  Stream<ScheduleSyncUpdate> watchScheduleItems(String travelId) async* {
    var isFirst = true;
    var reconciled = false;

    ScheduleItemModel? parse(DocumentSnapshot<Map<String, dynamic>> doc) {
      try {
        final data = Map<String, dynamic>.from(doc.data() ?? const {});
        data['id'] = doc.id;
        data['travelId'] = travelId;
        return ScheduleItemModel.fromJson(data);
      } catch (_) {
        return null; // 손상된 문서는 건너뛴다
      }
    }

    try {
      await for (final snap
          in _schedules(travelId).snapshots(includeMetadataChanges: true)) {
        final fromCache = snap.metadata.isFromCache;

        final changes = <ScheduleChange>[];
        for (final change in snap.docChanges) {
          if (change.doc.metadata.hasPendingWrites) continue; // 내 쓰기 에코
          if (change.type == DocumentChangeType.removed) {
            changes.add(ScheduleChange(
                type: ScheduleChangeType.removed, id: change.doc.id));
            continue;
          }
          final item = parse(change.doc);
          if (item == null) continue;
          changes.add(ScheduleChange(
            type: change.type == DocumentChangeType.added
                ? ScheduleChangeType.added
                : ScheduleChangeType.modified,
            id: item.id,
            item: item,
          ));
        }

        final items = snap.docs.map(parse).whereType<ScheduleItemModel>().toList();

        // 서버 기준 첦 전체 스냅샷에서만 "없는 항목 삭제"를 수행
        final reconcile = !fromCache && !reconciled;
        if (reconcile) reconciled = true;

        yield ScheduleSyncUpdate(
          items: items,
          changes: changes,
          isFromCache: fromCache,
          isFirst: isFirst,
          reconcile: reconcile,
        );
        isFirst = false;
      }
    } on FirebaseException catch (_) {
      // 권한 상실 등은 watchTravelPlan 쪽에서 처리한다.
    }
  }

  /// 멤버 목록 실시간 구독 (users 프로필은 캐시하여 한 번만 조회)
  Stream<List<TravelMemberModel>> watchMembers(String travelId) async* {
    final profiles = <String, UserModel>{};
    try {
      await for (final snap
          in _plansCollection.doc(travelId).collection('members').snapshots()) {
        final members = await Future.wait(snap.docs.map((doc) async {
          var member = TravelMemberModel.fromJson(travelId, doc.data(),
              fallbackUserId: doc.id);
          var profile = profiles[member.userId];
          if (profile == null) {
            try {
              final userDoc =
                  await _firestore.collection('users').doc(member.userId).get();
              if (userDoc.exists && userDoc.data() != null) {
                profile = UserModel.fromJson(userDoc.data()!);
                profiles[member.userId] = profile;
              }
            } catch (_) {}
          }
          if (profile != null) {
            member = member.copyWith(
              nickname: profile.nickname,
              email: profile.email,
              profileImageUrl: profile.profileImageUrl,
            );
          }
          return member;
        }));
        members.sort((a, b) {
          if (a.isOwner != b.isOwner) return a.isOwner ? -1 : 1;
          return a.joinedAt.compareTo(b.joinedAt);
        });
        yield members;
      }
    } on FirebaseException catch (_) {}
  }

  /// 소유자 전용 삭제: 일정/멤버/초대 코드 인덱스/메인 문서를 함께 제거
  @override
  Future<void> deleteTravelPlan(String travelId) async {
    final docRef = _plansCollection.doc(travelId);

    final schedulesSnapshot = await docRef.collection('schedules').get();
    final membersSnapshot = await docRef.collection('members').get();
    final eventsSnapshot = await docRef.collection('events').get();
    final planDoc = await docRef.get();
    final inviteCode = planDoc.data()?['inviteCode'] as String?;

    final batch = _firestore.batch();
    for (final doc in schedulesSnapshot.docs) {
      batch.delete(doc.reference);
    }
    for (final doc in membersSnapshot.docs) {
      batch.delete(doc.reference);
    }
    for (final doc in eventsSnapshot.docs) {
      batch.delete(doc.reference);
    }
    if (inviteCode != null && inviteCode.isNotEmpty) {
      batch.delete(_inviteCodes.doc(inviteCode));
    }
    batch.delete(docRef);

    await batch.commit();
  }

  // ───────────────── 알림 이벤트 ─────────────────

  /// 공유 일정 저장 완료 이벤트 기록: travel_plans/{id}/events/{auto}
  ///
  /// - 인앱 알림 목록이 이 문서를 collectionGroup('events')로 읽는다. (memberIds = 저장 시점 멤버)
  /// - Cloud Function(functions/index.js)이 이 문서 생성을 감지해 FCM push를 발송한다.
  /// 다른 구성원이 없으면(혼자 쓰는 여행) 기록하지 않는다.
  Future<void> publishScheduleSavedEvent({
    required String travelId,
    required String actorId,
    required String actorName,
    required int added,
    required int updated,
    required int removed,
  }) async {
    final planDoc = await _plansCollection.doc(travelId).get();
    final data = planDoc.data();
    if (data == null) return;

    final memberIds = List<String>.from(data['memberIds'] as List? ?? const []);
    if (!memberIds.contains(actorId)) return;
    if (memberIds.every((id) => id == actorId)) return;

    await _plansCollection.doc(travelId).collection('events').add({
      'type': 'schedule_saved',
      'travelId': travelId,
      'travelTitle': data['title'] as String? ?? '여행 일정',
      'actorId': actorId,
      'actorName': actorName,
      'added': added,
      'updated': updated,
      'removed': removed,
      'memberIds': memberIds,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ───────────────────────── 공유 / 멤버십 ─────────────────────────

  String _generateInviteCode() {
    final random = Random.secure();
    return List.generate(
      inviteCodeLength,
      (_) => _codeAlphabet[random.nextInt(_codeAlphabet.length)],
    ).join();
  }

  /// 소유자로서 여행을 원격에 올리고 유일한 초대 코드를 발급한다.
  /// 이미 발급된 코드가 있으면 그대로 반환한다.
  Future<String> issueInviteCode({
    required TravelPlanModel plan,
    required List<ScheduleItemModel> items,
    required UserModel owner,
  }) async {
    final planRef = _plansCollection.doc(plan.travelId);

    // 1. 메타 + 일정 업로드 (오프라인에서 만든 여행 포함), ownerId/memberIds 기록
    await saveTravelPlan(plan.copyWith(ownerId: owner.userId));
    await saveScheduleItems(plan.travelId, items);

    final existing = (await planRef.get()).data()?['inviteCode'] as String?;
    var code = existing;

    // 2. 코드 예약: invite_codes/{code} 존재 여부를 트랜잭션으로 검사해 중복 방지
    if (code == null || code.isEmpty) {
      for (var attempt = 0; attempt < 10 && code == null; attempt++) {
        final candidate = _generateInviteCode();
        final ok = await _firestore.runTransaction<bool>((tx) async {
          final codeRef = _inviteCodes.doc(candidate);
          if ((await tx.get(codeRef)).exists) return false;
          tx.set(codeRef, {
            'planId': plan.travelId,
            'ownerId': owner.userId,
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.update(planRef, {'inviteCode': candidate});
          return true;
        });
        if (ok) code = candidate;
      }
      if (code == null) {
        throw const TravelShareException(
            '초대 코드를 생성하지 못했습니다. 잠시 후 다시 시도해 주세요.');
      }
    }

    // 3. 소유자 멤버 문서 보장
    await planRef.collection('members').doc(owner.userId).set({
      'planId': plan.travelId,
      'userId': owner.userId,
      'role': TravelMemberRole.owner,
      'joinedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return code;
  }

  /// 초대 코드로 EDITOR 참여. 이미 멤버면 쓰기 없이 현재 데이터를 반환한다.
  Future<RemoteJoinResult> joinByInviteCode({
    required String code,
    required UserModel user,
  }) async {
    final codeSnap = await _inviteCodes.doc(code).get();
    final planId = codeSnap.data()?['planId'] as String?;
    if (!codeSnap.exists || planId == null) {
      throw const TravelShareException('유효하지 않은 초대 코드입니다. 코드를 다시 확인해 주세요.');
    }

    final planRef = _plansCollection.doc(planId);

    // 이미 멤버인지 확인: 비멤버는 보안 규칙상 읽기가 거부된다(permission-denied).
    var alreadyMember = false;
    try {
      final snap = await planRef.get();
      final ids = List<String>.from(snap.data()?['memberIds'] ?? const []);
      alreadyMember = snap.exists && ids.contains(user.userId);
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }

    if (!alreadyMember) {
      final batch = _firestore.batch();
      batch.update(planRef, {
        'memberIds': FieldValue.arrayUnion([user.userId]),
      });
      batch.set(planRef.collection('members').doc(user.userId), {
        'planId': planId,
        'userId': user.userId,
        'role': TravelMemberRole.editor,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      try {
        await batch.commit();
      } on FirebaseException catch (e) {
        if (e.code == 'not-found') {
          throw const TravelShareException('이 초대 코드의 여행이 더 이상 존재하지 않습니다.');
        }
        rethrow;
      }
    }

    final planDoc = await planRef.get();
    if (!planDoc.exists || planDoc.data() == null) {
      throw const TravelShareException('이 초대 코드의 여행이 더 이상 존재하지 않습니다.');
    }

    return RemoteJoinResult(
      plan: _planFromDoc(planDoc),
      items: await getScheduleItems(planId),
      members: await getMembers(planId),
      alreadyMember: alreadyMember,
    );
  }

  /// 멤버 목록 + users 프로필 조회
  Future<List<TravelMemberModel>> getMembers(String travelId) async {
    final snapshot =
        await _plansCollection.doc(travelId).collection('members').get();

    final members = await Future.wait(snapshot.docs.map((doc) async {
      var member = TravelMemberModel.fromJson(travelId, doc.data(),
          fallbackUserId: doc.id);
      try {
        final userDoc =
            await _firestore.collection('users').doc(member.userId).get();
        if (userDoc.exists && userDoc.data() != null) {
          final profile = UserModel.fromJson(userDoc.data()!);
          member = member.copyWith(
            nickname: profile.nickname,
            email: profile.email,
            profileImageUrl: profile.profileImageUrl,
          );
        }
      } catch (_) {}
      return member;
    }));

    members.sort((a, b) {
      if (a.isOwner != b.isOwner) return a.isOwner ? -1 : 1;
      return a.joinedAt.compareTo(b.joinedAt);
    });
    return members;
  }

  /// 비소유 멤버의 여행 나가기 (memberIds + members 문서 제거)
  Future<void> leaveTravelPlan(String travelId, String uid) async {
    final planRef = _plansCollection.doc(travelId);
    final batch = _firestore.batch();
    batch.update(planRef, {
      'memberIds': FieldValue.arrayRemove([uid]),
    });
    batch.delete(planRef.collection('members').doc(uid));
    await batch.commit();
  }
}
