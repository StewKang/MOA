import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 일정 저장 요약 (편집 세션 동안 사용자가 바꾼 항목 수)
@immutable
class ScheduleSaveSummary {
  final int added;
  final int updated;
  final int removed;

  const ScheduleSaveSummary({
    this.added = 0,
    this.updated = 0,
    this.removed = 0,
  });

  bool get isEmpty => added == 0 && updated == 0 && removed == 0;

  String get label {
    final parts = <String>[
      if (added > 0) '추가 $added',
      if (updated > 0) '수정 $updated',
      if (removed > 0) '삭제 $removed',
    ];
    return parts.join(' · ');
  }
}

/// 앱 우측 상단 알림 목록에 표시되는 항목.
/// travel_plans/{id}/events/{eventId} 문서(type = schedule_saved)에서 만들어진다.
@immutable
class AppNotification {
  final String id;
  final String travelId;
  final String travelTitle;
  final String actorId;
  final String actorName;
  final ScheduleSaveSummary summary;
  final DateTime createdAt;

  const AppNotification({
    required this.id,
    required this.travelId,
    required this.travelTitle,
    required this.actorId,
    required this.actorName,
    required this.summary,
    required this.createdAt,
  });

  String get message {
    final detail = summary.isEmpty ? '' : ' (${summary.label})';
    return '$actorName님이 일정을 저장했습니다$detail';
  }

  factory AppNotification.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final raw = data['createdAt'];
    final createdAt = raw is Timestamp
        ? raw.toDate()
        // serverTimestamp 가 아직 확정되지 않은 로컬 스냅샷
        : DateTime.now();
    return AppNotification(
      id: doc.id,
      travelId: data['travelId'] as String? ?? doc.reference.parent.parent?.id ?? '',
      travelTitle: data['travelTitle'] as String? ?? '여행 일정',
      actorId: data['actorId'] as String? ?? '',
      actorName: data['actorName'] as String? ?? '동행자',
      summary: ScheduleSaveSummary(
        added: (data['added'] as num?)?.toInt() ?? 0,
        updated: (data['updated'] as num?)?.toInt() ?? 0,
        removed: (data['removed'] as num?)?.toInt() ?? 0,
      ),
      createdAt: createdAt,
    );
  }
}
