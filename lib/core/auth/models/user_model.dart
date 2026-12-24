import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// ERD users 테이블 규격 기반 사용자 모델
@immutable
class UserModel {
  final String userId;
  final String email;
  final String nickname;
  final String? profileImageUrl;
  final DateTime createdAt;

  const UserModel({
    required this.userId,
    required this.email,
    required this.nickname,
    this.profileImageUrl,
    required this.createdAt,
  });

  UserModel copyWith({
    String? userId,
    String? email,
    String? nickname,
    String? profileImageUrl,
    DateTime? createdAt,
  }) {
    return UserModel(
      userId: userId ?? this.userId,
      email: email ?? this.email,
      nickname: nickname ?? this.nickname,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'email': email,
      'nickname': nickname,
      'profileImageUrl': profileImageUrl,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic value) {
      if (value is String) return DateTime.parse(value);
      if (value is Timestamp) return value.toDate();
      return DateTime.now();
    }

    return UserModel(
      userId: json['userId'] as String? ?? json['user_id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      nickname: json['nickname'] as String? ?? '여행가',
      profileImageUrl: json['profileImageUrl'] as String? ?? json['profile_image_url'] as String?,
      createdAt: parseDate(json['createdAt'] ?? json['created_at']),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'user_id': userId,
      'email': email,
      'nickname': nickname,
      'profile_image_url': profileImageUrl,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory UserModel.fromSqliteMap(Map<String, dynamic> map) {
    return UserModel(
      userId: map['user_id'] as String,
      email: map['email'] as String,
      nickname: map['nickname'] as String,
      profileImageUrl: map['profile_image_url'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
