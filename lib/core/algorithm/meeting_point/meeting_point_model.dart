
import 'package:flutter/foundation.dart';

/// 위도와 경도를 나타내는 좌표 모델
@immutable
class MeetingPointCoordinate {
  final double latitude;
  final double longitude;

  const MeetingPointCoordinate({
    required this.latitude,
    required this.longitude,
  });

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
      };

  factory MeetingPointCoordinate.fromJson(
    Map<String, dynamic> json,
  ) {
    return MeetingPointCoordinate(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
    );
  }
}

/// 참여자의 출발 정보
@immutable
class DeparturePoint {
  final String userId;
  final String userName;
  final String locationName;
  final double latitude;
  final double longitude;

  /// transit, walk, car
  final String transportMode;

  /// 참여자가 출발할 예정인 시간
  final DateTime? departureTime;

  const DeparturePoint({
    required this.userId,
    required this.userName,
    required this.latitude,
    required this.longitude,
    this.locationName = '',
    this.transportMode = 'transit',
    this.departureTime,
  });

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'userName': userName,
      'locationName': locationName,
      'latitude': latitude,
      'longitude': longitude,
      'transportMode': transportMode,
      'departureTime': departureTime?.toIso8601String(),
    };
  }

  factory DeparturePoint.fromJson(
    Map<String, dynamic> json,
  ) {
    return DeparturePoint(
      userId: json['userId'] as String,
      userName: json['userName'] as String,
      locationName: json['locationName'] as String? ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      transportMode:
          json['transportMode'] as String? ?? 'transit',
      departureTime: json['departureTime'] == null
          ? null
          : DateTime.tryParse(
              json['departureTime'].toString(),
            ),
    );
  }
}

/// 참여자 한 명의 집결지까지 이동 결과
@immutable
class ParticipantTravelTime {
  final String userId;
  final String userName;
  final String transportMode;

  final int travelTimeMinutes;
  final int distanceMeters;
  final int transferCount;

  /// 실제 API 경로인지 추정 경로인지 구분
  final bool isFallback;

  /// 실제 경로 좌표
  final List<MeetingPointCoordinate> routePoints;

  const ParticipantTravelTime({
    required this.userId,
    required this.userName,
    required this.transportMode,
    required this.travelTimeMinutes,
    required this.distanceMeters,
    this.transferCount = 0,
    this.isFallback = false,
    this.routePoints = const [],
  });

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'userName': userName,
        'transportMode': transportMode,
        'travelTimeMinutes': travelTimeMinutes,
        'distanceMeters': distanceMeters,
        'transferCount': transferCount,
        'isFallback': isFallback,
        'routePoints':
            routePoints.map((e) => e.toJson()).toList(),
      };

  factory ParticipantTravelTime.fromJson(
    Map<String, dynamic> json,
  ) {
    return ParticipantTravelTime(
      userId: json['userId'] as String,
      userName: json['userName'] as String,
      transportMode:
          json['transportMode'] as String? ?? 'transit',
      travelTimeMinutes:
          (json['travelTimeMinutes'] as num).toInt(),
      distanceMeters:
          (json['distanceMeters'] as num).toInt(),
      transferCount:
          (json['transferCount'] as num?)?.toInt() ?? 0,
      isFallback: json['isFallback'] as bool? ?? false,
      routePoints: (json['routePoints'] as List<dynamic>?)
              ?.map(
                (e) => MeetingPointCoordinate.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          const [],
    );
  }
}

/// 최종 추천 집결지 결과
@immutable
class RecommendedMeetingPoint {
  final String locationName;
  final String address;

  final double latitude;
  final double longitude;

  /// 모든 참여자의 평균 이동시간
  final double averageTravelTimeMinutes;

  /// 가장 오래 걸리는 참여자의 이동시간
  final int maxTravelTimeMinutes;

  /// 최적화 목적함수 결과
  final double cost;

  /// 참여자별 이동 결과
  final List<ParticipantTravelTime> participantTimes;

  final String? description;

  /// 사용자가 주변 추천 장소 등에서 직접 지정한 집결지인지 (알고리즘 추천이 아님)
  final bool isCustom;

  const RecommendedMeetingPoint({
    required this.locationName,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.averageTravelTimeMinutes,
    this.maxTravelTimeMinutes = 0,
    this.cost = 0,
    this.participantTimes = const [],
    this.description,
    this.isCustom = false,
  });

  Map<String, dynamic> toJson() => {
        'locationName': locationName,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'averageTravelTimeMinutes':
            averageTravelTimeMinutes,
        'maxTravelTimeMinutes': maxTravelTimeMinutes,
        'cost': cost,
        'participantTimes':
            participantTimes.map((e) => e.toJson()).toList(),
        'description': description,
        'isCustom': isCustom,
      };

  factory RecommendedMeetingPoint.fromJson(
    Map<String, dynamic> json,
  ) {
    return RecommendedMeetingPoint(
      locationName: json['locationName'] as String,
      address: json['address'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      averageTravelTimeMinutes:
          (json['averageTravelTimeMinutes'] as num).toDouble(),
      maxTravelTimeMinutes:
          (json['maxTravelTimeMinutes'] as num?)?.toInt() ?? 0,
      cost: (json['cost'] as num?)?.toDouble() ?? 0,
      participantTimes:
          (json['participantTimes'] as List<dynamic>?)
                  ?.map(
                    (e) => ParticipantTravelTime.fromJson(
                      Map<String, dynamic>.from(e as Map),
                    ),
                  )
                  .toList() ??
              const [],
      description: json['description'] as String?,
      isCustom: json['isCustom'] as bool? ?? false,
    );
  }
}
