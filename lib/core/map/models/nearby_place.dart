import 'package:flutter/foundation.dart';

import 'place_candidate.dart';

/// 집결지 주변 추천 장소 (음식점/명소/카페)
@immutable
class NearbyPlace {
  final PlaceCandidate place;

  /// 표시용 분류: '음식점' | '명소' | '카페'
  final String categoryLabel;

  /// 기준 지점(집결지 후보)으로부터의 직선거리(m)
  final int distanceMeters;

  const NearbyPlace({
    required this.place,
    required this.categoryLabel,
    required this.distanceMeters,
  });

  String get distanceLabel => distanceMeters >= 1000
      ? '${(distanceMeters / 1000).toStringAsFixed(1)}km'
      : '${distanceMeters}m';

  /// 카카오 category_name(예: "음식점 > 한식 > 국밥")의 마지막 세부 분류
  String get detailCategory {
    final parts = place.categoryName.split('>').map((e) => e.trim()).toList();
    return parts.isEmpty ? '' : parts.last;
  }
}
