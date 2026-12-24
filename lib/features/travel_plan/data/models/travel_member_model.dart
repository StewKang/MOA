import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 여행 계획 내 멤버 역할 상수
class TravelMemberRole {
  TravelMemberRole._();

  static const String owner = 'OWNER';
  static const String editor = 'EDITOR';
}

/// ERD travel_members (plan_id, user_id, role, joined_at) + users 프로필 조인 모델
@immutable
class TravelMemberModel {
  final String planId;
  final String userId;
  final String role;
  final DateTime joinedAt;

  // users 테이블 조인 정보 (미동기화 시 null)
  final String? nickname;
  final String? email;
  final String? profileImageUrl;

  const TravelMemberModel({
    required this.planId,
    required this.userId,
    required this.role,
    required this.joinedAt,
    this.nickname,
    this.email,
    this.profileImageUrl,
  });

  bool get isOwner => role == TravelMemberRole.owner;

  String get displayName =>
      (nickname != null && nickname!.isNotEmpty) ? nickname! : '여행 멤버';

  TravelMemberModel copyWith({
    String? nickname,
    String? email,
    String? profileImageUrl,
  }) {
    return TravelMemberModel(
      planId: planId,
      userId: userId,
      role: role,
      joinedAt: joinedAt,
      nickname: nickname ?? this.nickname,
      email: email ?? this.email,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
    );
  }

  /// Firestore travel_plans/{planId}/members/{userId} 문서 직렬화
  Map<String, dynamic> toJson() => {
        'planId': planId,
        'userId': userId,
        'role': role,
        'joinedAt': joinedAt.toIso8601String(),
      };

  factory TravelMemberModel.fromJson(
    String planId,
    Map<String, dynamic> json, {
    String? fallbackUserId,
  }) {
    final raw = json['joinedAt'];
    final joinedAt = raw is Timestamp
        ? raw.toDate()
        : (raw is String ? DateTime.tryParse(raw) : null) ?? DateTime.now();
    return TravelMemberModel(
      planId: planId,
      userId: json['userId'] as String? ?? fallbackUserId ?? '',
      role: json['role'] as String? ?? TravelMemberRole.editor,
      joinedAt: joinedAt,
    );
  }

  Map<String, dynamic> toSqliteMap() => {
        'plan_id': planId,
        'user_id': userId,
        'role': role,
        'joined_at': joinedAt.toIso8601String(),
      };

  /// travel_members LEFT JOIN users 결과 행 역직렬화
  factory TravelMemberModel.fromSqliteMap(Map<String, dynamic> map) {
    return TravelMemberModel(
      planId: map['plan_id'] as String,
      userId: map['user_id'] as String,
      role: map['role'] as String? ?? TravelMemberRole.editor,
      joinedAt: DateTime.tryParse(map['joined_at'] as String? ?? '') ??
          DateTime.now(),
      nickname: map['nickname'] as String?,
      email: map['email'] as String?,
      profileImageUrl: map['profile_image_url'] as String?,
    );
  }
}

/// 공유/참여 과정에서 사용자에게 그대로 보여줄 수 있는 도메인 예외
class TravelShareException implements Exception {
  final String message;

  /// true이면 UI에서 Google 로그인 유도 시트를 띄워야 한다.
  final bool requiresLogin;

  const TravelShareException(this.message, {this.requiresLogin = false});

  @override
  String toString() => message;
}

/// 초대 코드 참여 결과
@immutable
class JoinTravelResult {
  final String travelId;
  final String title;
  final bool alreadyMember;

  const JoinTravelResult({
    required this.travelId,
    required this.title,
    required this.alreadyMember,
  });
}
