import 'dart:math' as math;
import '../../../features/travel_plan/data/models/schedule_item_model.dart';
import '../models/place_candidate.dart';
import '../models/transit_route_summary.dart';
import 'kakao_search_service.dart';

/// 이동 수단별 경로 및 소요시간 계산 서비스 인터페이스
abstract class TransitRouteService {
  Future<TransitRouteSummary> calculateTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  );

  Future<TransitRouteSummary> calculateRouteForMode({
    required PlaceCandidate origin,
    required PlaceCandidate destination,
    required String transportMode,
  });
}

/// 카카오/공공데이터 연동 및 이동수단 5종 좌표/거리 기반 소요시간 산출 서비스
class KakaoTransitRouteService implements TransitRouteService {
  final KakaoSearchService _searchService = KakaoSearchService();

  @override
  Future<TransitRouteSummary> calculateTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    return calculateRouteForMode(
      origin: origin,
      destination: destination,
      transportMode: '버스',
    );
  }

  @override
  Future<TransitRouteSummary> calculateRouteForMode({
    required PlaceCandidate origin,
    required PlaceCandidate destination,
    required String transportMode,
  }) async {
    final mode = normalizeTransportMode(transportMode);

    // 좌표 정보가 없는 텍스트 입력 장소인 경우 위치 조회 시도
    PlaceCandidate resolvedOrigin = origin;
    PlaceCandidate resolvedDestination = destination;

    if (origin.latitude == 0.0 && origin.longitude == 0.0 && _searchService.hasRestApiKey) {
      try {
        final results = await _searchService.searchKeyword(origin.placeName);
        if (results.isNotEmpty) resolvedOrigin = results.first;
      } catch (_) {}
    }

    if (destination.latitude == 0.0 && destination.longitude == 0.0 && _searchService.hasRestApiKey) {
      try {
        final results = await _searchService.searchKeyword(destination.placeName);
        if (results.isNotEmpty) resolvedDestination = results.first;
      } catch (_) {}
    }

    try {
      // 원격 외부 API 연동 슬롯 (미래 Mobility API)
      final remoteRoute = await _fetchRemoteTransitApi(resolvedOrigin, resolvedDestination, mode);
      if (remoteRoute != null) {
        return remoteRoute;
      }
    } catch (_) {}

    // 이동수단 5종 특성이 반영된 현실적인 폴백(Fallback) 소요시간 계산
    return _calculateModeSpecificRoute(resolvedOrigin, resolvedDestination, mode);
  }

  Future<TransitRouteSummary?> _fetchRemoteTransitApi(
    PlaceCandidate origin,
    PlaceCandidate destination,
    String mode,
  ) async {
    return null;
  }

  /// 이동수단 5종(`지하철`, `버스`, `자동차`, `도보`, `기타`)별 소요시간/거리 계산 로직
  TransitRouteSummary _calculateModeSpecificRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
    String mode,
  ) {
    final distanceMeters = _calculateHaversineDistance(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );

    // 기본값 안전장치 (동일 위치나 0m일 경우 최소 거리 설정)
    final baseDistance = distanceMeters > 0 ? distanceMeters : 1000;

    double windingFactor = 1.3;
    double avgSpeedKmH = 25.0;
    int baseWaitingTimeMinutes = 5;
    int estimatedFare = 1400;
    int transferCount = 0;

    switch (mode) {
      case '도보':
        windingFactor = 1.2;
        avgSpeedKmH = 4.2; // 보행 속도 약 70m/분
        baseWaitingTimeMinutes = 0;
        estimatedFare = 0;
        transferCount = 0;
        break;

      case '지하철':
        windingFactor = 1.25;
        avgSpeedKmH = 32.0;
        baseWaitingTimeMinutes = 5;
        estimatedFare = 1400;
        transferCount = (baseDistance > 15000) ? 1 : 0;
        break;

      case '버스':
        windingFactor = 1.35;
        avgSpeedKmH = 20.0;
        baseWaitingTimeMinutes = 6;
        estimatedFare = 1400;
        transferCount = (baseDistance > 10000) ? 1 : 0;
        break;

      case '자동차':
        windingFactor = 1.3;
        avgSpeedKmH = 30.0; // 도심 통행 속도
        baseWaitingTimeMinutes = 3; // 신호/주차 대기
        estimatedFare = 0;
        transferCount = 0;
        break;

      case '기타':
      default:
        windingFactor = 1.3;
        avgSpeedKmH = 25.0;
        baseWaitingTimeMinutes = 5;
        estimatedFare = 1400;
        transferCount = 0;
        break;
    }

    final estimatedRouteMeters = (baseDistance * windingFactor).round();
    final distanceKm = estimatedRouteMeters / 1000.0;
    final travelMinutes = ((distanceKm / avgSpeedKmH) * 60).round();
    final totalDurationMinutes = math.max(mode == '도보' ? 1 : 5, travelMinutes + baseWaitingTimeMinutes);

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: estimatedRouteMeters,
      totalDurationMinutes: totalDurationMinutes,
      estimatedFare: estimatedFare,
      transferCount: transferCount,
      primaryMode: '$mode (예상)',
      isFallback: true,
    );
  }

  int _calculateHaversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    if (lat1 == 0.0 || lon1 == 0.0 || lat2 == 0.0 || lon2 == 0.0) {
      return 3000; // 좌표 미제공 시 기본 3km 추정
    }

    const double earthRadiusMeters = 6371000.0;
    final double dLat = _toRadians(lat2 - lat1);
    final double dLon = _toRadians(lon2 - lon1);

    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);

    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

    return (earthRadiusMeters * c).round();
  }

  double _toRadians(double degree) => degree * (math.pi / 180.0);
}
