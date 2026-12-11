import 'dart:math' as math;
import '../models/place_candidate.dart';
import '../models/transit_route_summary.dart';

/// 대중교통 경로 계산 서비스 인터페이스
abstract class TransitRouteService {
  Future<TransitRouteSummary> calculateTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  );
}

/// 카카오/공공데이터 연동 슬롯 및 Haversine 좌표/거리 기반 대중교통 폴백 계산 서비스
class KakaoTransitRouteService implements TransitRouteService {
  @override
  Future<TransitRouteSummary> calculateTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    try {
      // 1. 실제 대중교통 API 연동 슬롯 (미래 Kakao Mobility 또는 ODaSay API 연동)
      final remoteRoute = await _fetchRemoteTransitApi(origin, destination);
      if (remoteRoute != null) {
        return remoteRoute;
      }
    } catch (_) {
      // API 실패 시 아래 좌표 기반 폴백 계산으로 자동 보정
    }

    // 2. 좌표/거리 기반 대중교통 예상 소요시간 폴백(Fallback) 계산 로직
    return _calculateFallbackRoute(origin, destination);
  }

  /// 외부 대중교통 API 연동 슬롯
  Future<TransitRouteSummary?> _fetchRemoteTransitApi(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    // 현재 단계에서는 외부 대중교통 API 키 유무를 확인하는 슬롯
    // 추후 Kakao Mobility API 또는 ODaSay API 응답 파싱 코드가 들어갈 위치입니다.
    return null;
  }

  /// Haversine 공식 기반 직선거리 및 도심 대중교통 평균 이동속도(약 22km/h) 산출 폴백 로직
  TransitRouteSummary _calculateFallbackRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) {
    final distanceMeters = _calculateHaversineDistance(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );

    // 도심 대중교통 환승/굴곡률 보정치 (직선거리의 약 1.35배 적용)
    final estimatedRouteMeters = (distanceMeters * 1.35).round();

    // 평균 소요시간 계산: 대중교통 평균속도 22km/h + 기본 대기/환승시간 6분
    final distanceKm = estimatedRouteMeters / 1000.0;
    final travelMinutes = ((distanceKm / 22.0) * 60).round();
    final totalDurationMinutes = math.max(10, travelMinutes + 6);

    // 요금 계산: 기본 요금 1,400원 + 10km 초과 시 5km당 100원 추가
    int estimatedFare = 1400;
    if (distanceKm > 10.0) {
      final extraKm = distanceKm - 10.0;
      estimatedFare += ((extraKm / 5.0).ceil() * 100);
    }

    // 환승 횟수 추정
    final transferCount = distanceKm > 15.0 ? 2 : (distanceKm > 5.0 ? 1 : 0);

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: estimatedRouteMeters,
      totalDurationMinutes: totalDurationMinutes,
      estimatedFare: estimatedFare,
      transferCount: transferCount,
      primaryMode: '대중교통 (예상)',
      isFallback: true,
    );
  }

  /// Haversine 공식: 두 위도/경도 좌표 간의 지구 표면 미터(m) 거리 계산
  int _calculateHaversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadiusMeters = 6371000.0; // 지구 반지름 (m)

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
