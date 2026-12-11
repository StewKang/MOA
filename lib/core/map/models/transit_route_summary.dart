import 'package:flutter/foundation.dart';
import 'place_candidate.dart';

/// 대중교통 경로 요약 정보 모델
@immutable
class TransitRouteSummary {
  final PlaceCandidate origin;
  final PlaceCandidate destination;
  final int totalDistanceMeters;
  final int totalDurationMinutes;
  final int estimatedFare;
  final int transferCount;
  final String primaryMode; // 예: "지하철 + 버스", "대중교통 (거리 추정)"
  final bool isFallback; // API 미연동/키 누락 시 좌표 거리 기반 폴백 계산 여부

  const TransitRouteSummary({
    required this.origin,
    required this.destination,
    required this.totalDistanceMeters,
    required this.totalDurationMinutes,
    this.estimatedFare = 1400,
    this.transferCount = 1,
    this.primaryMode = '대중교통',
    this.isFallback = false,
  });

  /// 거리 포맷팅 (예: "12.5 km" 또는 "850 m")
  String get formattedDistance {
    if (totalDistanceMeters >= 1000) {
      final km = (totalDistanceMeters / 1000).toStringAsFixed(1);
      return '$km km';
    }
    return '$totalDistanceMeters m';
  }

  /// 소요 시간 포맷팅 (예: "1시간 20분" 또는 "35분")
  String get formattedDuration {
    final hours = totalDurationMinutes ~/ 60;
    final mins = totalDurationMinutes % 60;
    if (hours > 0 && mins > 0) {
      return '$hours시간 $mins분';
    } else if (hours > 0) {
      return '$hours시간';
    } else {
      return '$mins분';
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'origin': origin.toJson(),
      'destination': destination.toJson(),
      'totalDistanceMeters': totalDistanceMeters,
      'totalDurationMinutes': totalDurationMinutes,
      'estimatedFare': estimatedFare,
      'transferCount': transferCount,
      'primaryMode': primaryMode,
      'isFallback': isFallback,
    };
  }
}
