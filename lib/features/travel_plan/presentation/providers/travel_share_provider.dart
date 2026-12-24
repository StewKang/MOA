import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/notifications/providers/notification_service_providers.dart';
import '../../data/models/travel_member_model.dart';
import '../../data/models/travel_plan_model.dart';
import 'travel_plan_provider.dart';

/// 공유/참여 유스케이스 진입점.
/// 다음 단계에서 Firestore snapshots() 리스너를 얹을 때도 UI는 이 경계만 사용한다.
class TravelShareController {
  final Ref _ref;

  TravelShareController(this._ref);

  /// 초대 코드 발급(최초 공유) 또는 기존 코드 조회
  Future<TravelPlanModel> share(String travelId) async {
    final plan = await _ref
        .read(syncTravelPlanRepositoryProvider)
        .shareTravelPlan(travelId);
    await _ref.read(travelPlanProvider.notifier).refreshAfterShare(travelId);
    _ref.invalidate(travelMembersProvider(travelId));
    _promptNotificationPermission();
    return plan;
  }

  /// 공유/참여는 "동행자의 일정 변경 알림"이 의미를 갖는 시점 — 권한을 한 번만 자연스럽게 요청한다.
  /// 실패/거부해도 공유 흐름에는 영향이 없다.
  void _promptNotificationPermission() {
    _ref
        .read(pushNotificationServiceProvider)
        .promptPermissionOnce()
        .catchError((Object _) {});
  }

  /// 초대 코드/공유 링크 문자열로 EDITOR 참여
  Future<JoinTravelResult> join(String input) async {
    final result = await _ref
        .read(syncTravelPlanRepositoryProvider)
        .joinTravelPlanByInviteCode(input);
    await _ref
        .read(travelPlanProvider.notifier)
        .refreshAfterShare(result.travelId);
    _promptNotificationPermission();
    return result;
  }
}

final travelShareControllerProvider =
    Provider<TravelShareController>((ref) => TravelShareController(ref));

/// 여행별 멤버 목록 실시간 스트림 (OWNER/EDITOR + users 프로필).
/// 로컬 캐시를 먼저 내보내고 Firestore 변경을 이어서 전달한다(autoDispose로 구독 해제).
final travelMembersProvider = StreamProvider.autoDispose
    .family<List<TravelMemberModel>, String>((ref, travelId) {
  return ref.read(syncTravelPlanRepositoryProvider).watchMembers(travelId);
});
