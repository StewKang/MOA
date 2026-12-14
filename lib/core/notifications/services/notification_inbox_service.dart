import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_notification.dart';

/// 인앱 알림 목록 (push 설정과 무관하게 항상 동작).
/// 내가 멤버인 모든 여행의 travel_plans/{id}/events 를 collectionGroup 으로 구독한다.
/// 이벤트 문서의 memberIds(저장 시점의 멤버)에 내 uid가 있는 것만 읽을 수 있다.
class NotificationInboxService {
  final FirebaseFirestore _firestore;

  NotificationInboxService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  /// 최신순 최대 50건. 내가 발생시킨 이벤트는 제외한다.
  /// (복합 인덱스: events 컬렉션 그룹 memberIds 배열 + createdAt 내림차순 → firestore.indexes.json)
  Stream<List<AppNotification>> watch(String uid) {
    return _firestore
        .collectionGroup('events')
        .where('memberIds', arrayContains: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map(AppNotification.fromDoc)
            .where((n) => n.actorId != uid)
            .toList());
  }

  String _readKey(String uid) => 'notif_last_read_ms_$uid';

  Future<DateTime> lastReadAt(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_readKey(uid)) ?? 0;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markAllRead(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_readKey(uid), DateTime.now().millisecondsSinceEpoch);
  }
}
