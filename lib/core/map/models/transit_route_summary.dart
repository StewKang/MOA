import 'package:flutter/foundation.dart';

import 'place_candidate.dart';

/// 경로를 구성하는 WGS84 좌표(위도/경도).
@immutable
class RouteCoordinate {
  final double latitude;
  final double longitude;

  const RouteCoordinate({
    required this.latitude,
    required this.longitude,
  });

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
      };

  factory RouteCoordinate.fromJson(Map<String, dynamic> json) {
    return RouteCoordinate(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
    );
  }
}

/// 이동 경로 요약 정보.
@immutable
class TransitRouteSummary {
  final PlaceCandidate origin;
  final PlaceCandidate destination;
  final int totalDistanceMeters;
  final int totalDurationMinutes;
  final int estimatedFare;
  final int transferCount;
  final String primaryMode;
  final bool isFallback;
  final List<RouteCoordinate> routePoints;
  final String? landingUrl;

  const TransitRouteSummary({
    required this.origin,
    required this.destination,
    required this.totalDistanceMeters,
    required this.totalDurationMinutes,
    this.estimatedFare = 0,
    this.transferCount = 0,
    this.primaryMode = '대중교통',
    this.isFallback = false,
    this.routePoints = const [],
    this.landingUrl,
  });

  String get formattedDistance {
    if (totalDistanceMeters >= 1000) {
      return '${(totalDistanceMeters / 1000).toStringAsFixed(1)} km';
    }
    return '$totalDistanceMeters m';
  }

  String get formattedDuration {
    final hours = totalDurationMinutes ~/ 60;
    final minutes = totalDurationMinutes % 60;
    if (hours > 0 && minutes > 0) return '$hours시간 $minutes분';
    if (hours > 0) return '$hours시간';
    return '$minutes분';
  }

  Map<String, dynamic> toJson() => {
        'origin': origin.toJson(),
        'destination': destination.toJson(),
        'totalDistanceMeters': totalDistanceMeters,
        'totalDurationMinutes': totalDurationMinutes,
        'estimatedFare': estimatedFare,
        'transferCount': transferCount,
        'primaryMode': primaryMode,
        'isFallback': isFallback,
        'routePoints': routePoints.map((point) => point.toJson()).toList(),
        'landingUrl': landingUrl,
      };

  factory TransitRouteSummary.fromJson(Map<String, dynamic> json) {
    return TransitRouteSummary(
      origin: PlaceCandidate.fromJson(
        Map<String, dynamic>.from(json['origin'] as Map),
      ),
      destination: PlaceCandidate.fromJson(
        Map<String, dynamic>.from(json['destination'] as Map),
      ),
      totalDistanceMeters: (json['totalDistanceMeters'] as num).toInt(),
      totalDurationMinutes: (json['totalDurationMinutes'] as num).toInt(),
      estimatedFare: (json['estimatedFare'] as num?)?.toInt() ?? 0,
      transferCount: (json['transferCount'] as num?)?.toInt() ?? 0,
      primaryMode: json['primaryMode'] as String? ?? '대중교통',
      isFallback: json['isFallback'] as bool? ?? false,
      routePoints: (json['routePoints'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((item) => RouteCoordinate.fromJson(
                    Map<String, dynamic>.from(item),
                  ))
              .toList() ??
          const [],
      landingUrl: json['landingUrl'] as String?,
    );
  }
}
