import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../models/place_candidate.dart';
import '../models/transit_route_summary.dart';
import 'kakao_search_service.dart';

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

/// 카카오 대중교통/도보 REST API와 카카오모빌리티 자동차 길찾기 연결.
class KakaoTransitRouteService implements TransitRouteService {
  final KakaoSearchService _searchService;
  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 15);

  KakaoTransitRouteService({
    KakaoSearchService? searchService,
    http.Client? client,
  })  : _searchService = searchService ?? KakaoSearchService(),
        _client = client ?? http.Client();

  @override
  Future<TransitRouteSummary> calculateTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) {
    return calculateRouteForMode(
      origin: origin,
      destination: destination,
      transportMode: '대중교통',
    );
  }

  String normalizeTransportMode(String rawMode) {
    final value = rawMode.trim().toLowerCase();
    if (value.contains('도보') || value.contains('walk')) return '도보';
    if (value.contains('자동차') ||
        value.contains('차량') ||
        value.contains('자가용') ||
        value.contains('car') ||
        value.contains('택시')) {
      return '자동차';
    }
    if (value.contains('자전거') || value.contains('bicycle')) return '자전거';
    if (value.contains('지하철') || value.contains('subway')) return '지하철';
    if (value.contains('버스') || value.contains('bus')) return '버스';
    if (value.contains('transit') || value.contains('대중교통')) return '대중교통';
    return '대중교통';
  }

  @override
  Future<TransitRouteSummary> calculateRouteForMode({
    required PlaceCandidate origin,
    required PlaceCandidate destination,
    required String transportMode,
  }) async {
    final mode = normalizeTransportMode(transportMode);
    final resolvedOrigin = await _resolvePlace(origin);
    final resolvedDestination = await _resolvePlace(destination);

    if (!_validPlace(resolvedOrigin) || !_validPlace(resolvedDestination)) {
      throw ArgumentError('출발지 또는 목적지 좌표가 올바르지 않습니다.');
    }

    if (_sameCoordinate(resolvedOrigin, resolvedDestination)) {
      return TransitRouteSummary(
        origin: resolvedOrigin,
        destination: resolvedDestination,
        totalDistanceMeters: 0,
        totalDurationMinutes: 0,
        primaryMode: mode,
        routePoints: [
          RouteCoordinate(
            latitude: resolvedOrigin.latitude,
            longitude: resolvedOrigin.longitude,
          ),
        ],
      );
    }

    try {
      if (!_searchService.hasRestApiKey) {
        throw StateError('카카오 REST API 키가 설정되지 않았습니다.');
      }

      switch (mode) {
        case '도보':
          return await _fetchWalkingRoute(
            resolvedOrigin,
            resolvedDestination,
          );
        case '자동차':
          return await _fetchDrivingRoute(
            resolvedOrigin,
            resolvedDestination,
          );
        case '자전거':
          return await _fetchBicycleRoute(
            resolvedOrigin,
            resolvedDestination,
          );
        case '지하철':
        case '버스':
        case '대중교통':
        default:
          return await _fetchPublicTransitRoute(
            resolvedOrigin,
            resolvedDestination,
            preferredMode: mode,
          );
      }
    } catch (_) {
      // API 권한/네트워크/경로 미발견 시 명시적으로 추정값으로 반환.
      return _calculateFallbackRoute(
        resolvedOrigin,
        resolvedDestination,
        mode,
      );
    }
  }

  Future<PlaceCandidate> _resolvePlace(PlaceCandidate place) async {
    if (_validPlace(place)) return place;
    if (!_searchService.hasRestApiKey || place.placeName.trim().isEmpty) {
      return place;
    }
    try {
      final results = await _searchService.searchKeyword(place.placeName);
      if (results.isNotEmpty) return results.first;
    } catch (_) {
      // 아래 좌표 검증에서 실패 처리한다.
    }
    return place;
  }

  Future<TransitRouteSummary> _fetchPublicTransitRoute(
    PlaceCandidate origin,
    PlaceCandidate destination, {
    required String preferredMode,
  }) async {
    final response = await _getJson(
      Uri.https('dapi.kakao.com', '/v2/routing/publictraffic', {
        'start_x': origin.longitude.toString(),
        'start_y': origin.latitude.toString(),
        'end_x': destination.longitude.toString(),
        'end_y': destination.latitude.toString(),
        's_name': origin.placeName,
        'e_name': destination.placeName,
        'input_coord': 'WGS84',
        'output_coord': 'WGS84',
      }),
      KakaoSearchService.restApiKey,
    );

    if (response['status'] != 'OK') {
      throw Exception('대중교통 경로 조회 실패: ${response['status']}');
    }

    final routes = (response['routes'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (routes.isEmpty) throw Exception('대중교통 경로가 없습니다.');

    // 버스/지하철을 명시적으로 선택한 경우 해당 유형이 포함된 경로만 평가한다.
    var eligibleRoutes = routes;
    if (preferredMode == '버스' || preferredMode == '지하철') {
      eligibleRoutes = routes.where((route) {
        final type = _asMap(route['properties'])['type']?.toString() ?? '';
        return _matchesTransitMode(type, preferredMode);
      }).toList();
      if (eligibleRoutes.isEmpty) {
        throw Exception('$preferredMode 경로를 찾지 못했습니다.');
      }
    }

    eligibleRoutes.sort((a, b) {
      final aTime = _asInt(
        _asMap(a['properties'])['totalTime'],
        fallback: 1 << 30,
      );
      final bTime = _asInt(
        _asMap(b['properties'])['totalTime'],
        fallback: 1 << 30,
      );
      return aTime.compareTo(bTime);
    });

    final route = eligibleRoutes.first;
    final properties = _asMap(route['properties']);
    final seconds = _asInt(properties['totalTime']);
    final meters = _asInt(properties['totalDistance']);
    if (seconds <= 0 || meters < 0) {
      throw Exception('대중교통 경로 요약 정보가 올바르지 않습니다.');
    }

    final fare = _asMap(properties['fare']);
    final steps = route['steps'] as List<dynamic>? ?? const [];

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: meters,
      totalDurationMinutes: (seconds / 60).ceil(),
      estimatedFare: _asInt(fare['value']),
      transferCount: _asInt(properties['transfers']),
      primaryMode: _transitTypeLabel(
        properties['type']?.toString() ?? '',
      ),
      isFallback: false,
      routePoints: _extractPublicTransitPoints(steps),
      landingUrl: _asNullableString(
        _asMap(response['properties'])['landingURL'],
      ),
    );
  }

  bool _matchesTransitMode(String apiType, String requestedMode) {
    if (requestedMode == '버스') {
      return apiType == 'BUS' || apiType == 'BUS_AND_SUBWAY';
    }
    if (requestedMode == '지하철') {
      return apiType == 'SUBWAY' || apiType == 'BUS_AND_SUBWAY';
    }
    return true;
  }

  Future<TransitRouteSummary> _fetchWalkingRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    final response = await _getJson(
      Uri.https('dapi.kakao.com', '/v2/routing/walk', {
        'start_x': origin.longitude.toString(),
        'start_y': origin.latitude.toString(),
        'end_x': destination.longitude.toString(),
        'end_y': destination.latitude.toString(),
        's_name': origin.placeName,
        'e_name': destination.placeName,
        'input_coord': 'WGS84',
        'output_coord': 'WGS84',
        'route_mode': 'BROAD_FIRST',
      }),
      KakaoSearchService.restApiKey,
    );

    if (response['status'] != 'OK') {
      throw Exception('도보 경로 조회 실패: ${response['status']}');
    }

    final route = _asMap(response['route']);
    if (route.isEmpty) throw Exception('도보 경로가 없습니다.');
    final properties = _asMap(route['properties']);
    final seconds = _asInt(properties['totalTime']);
    final meters = _asInt(properties['totalDistance']);
    if (seconds <= 0 || meters < 0) {
      throw Exception('도보 경로 요약 정보가 올바르지 않습니다.');
    }

    final points = <RouteCoordinate>[];
    final legs = route['legs'] as List<dynamic>? ?? const [];
    for (final leg in legs) {
      final steps = _asMap(leg)['steps'] as List<dynamic>? ?? const [];
      points.addAll(_extractPathPoints(steps));
    }

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: meters,
      totalDurationMinutes: (seconds / 60).ceil(),
      estimatedFare: 0,
      transferCount: 0,
      primaryMode: '도보',
      isFallback: false,
      routePoints: _deduplicatePoints(points),
      landingUrl: _asNullableString(properties['landingUrl']),
    );
  }

  Future<TransitRouteSummary> _fetchBicycleRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    final response = await _getJson(
      Uri.https('dapi.kakao.com', '/v2/routing/bicycle', {
        'start_x': origin.longitude.toString(),
        'start_y': origin.latitude.toString(),
        'end_x': destination.longitude.toString(),
        'end_y': destination.latitude.toString(),
        's_name': origin.placeName,
        'e_name': destination.placeName,
        'input_coord': 'WGS84',
        'output_coord': 'WGS84',
        'route_mode': 'BIKE_ONLY',
      }),
      KakaoSearchService.restApiKey,
    );

    if (response['status'] != 'OK') {
      throw Exception('자전거 경로 조회 실패: ${response['status']}');
    }

    final route = _asMap(response['route']);
    final properties = _asMap(route['properties']);
    final seconds = _asInt(properties['totalTime']);
    final meters = _asInt(properties['totalDistance']);
    if (seconds <= 0 || meters < 0) {
      throw Exception('자전거 경로 요약 정보가 올바르지 않습니다.');
    }

    final points = <RouteCoordinate>[];
    for (final leg in route['legs'] as List<dynamic>? ?? const []) {
      points.addAll(
        _extractPathPoints(_asMap(leg)['steps'] as List<dynamic>? ?? const []),
      );
    }

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: meters,
      totalDurationMinutes: (seconds / 60).ceil(),
      estimatedFare: 0,
      transferCount: 0,
      primaryMode: '자전거',
      isFallback: false,
      routePoints: _deduplicatePoints(points),
      landingUrl: _asNullableString(properties['landingUrl']),
    );
  }

  Future<TransitRouteSummary> _fetchDrivingRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
  ) async {
    final originValue =
        '${origin.longitude},${origin.latitude},name=${origin.placeName}';
    final destinationValue =
        '${destination.longitude},${destination.latitude},name=${destination.placeName}';

    final response = await _getJson(
      Uri.https('apis-navi.kakaomobility.com', '/v1/directions', {
        'origin': originValue,
        'destination': destinationValue,
        'priority': 'TIME',
        'alternatives': 'false',
        'summary': 'false',
        'road_details': 'false',
        'car_fuel': 'GASOLINE',
        'car_hipass': 'false',
      }),
      KakaoSearchService.restApiKey,
    );

    final routes = (response['routes'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (routes.isEmpty) throw Exception('자동차 경로가 없습니다.');

    final route = routes.first;
    if (_asInt(route['result_code'], fallback: -1) != 0) {
      throw Exception('자동차 길찾기 실패: ${route['result_msg']}');
    }

    final summary = _asMap(route['summary']);
    final distance = _asInt(summary['distance']);
    final durationSeconds = _asInt(summary['duration']);
    if (distance <= 0 || durationSeconds <= 0) {
      throw Exception('자동차 경로 요약 정보가 올바르지 않습니다.');
    }

    final fare = _asMap(summary['fare']);
    final points = <RouteCoordinate>[];
    for (final section in route['sections'] as List<dynamic>? ?? const []) {
      final roads = _asMap(section)['roads'] as List<dynamic>? ?? const [];
      for (final road in roads) {
        final vertexes = _asMap(road)['vertexes'] as List<dynamic>? ?? const [];
        for (var i = 0; i + 1 < vertexes.length; i += 2) {
          final lng = (vertexes[i] as num?)?.toDouble();
          final lat = (vertexes[i + 1] as num?)?.toDouble();
          if (lat == null || lng == null || !_validCoordinate(lat, lng)) {
            continue;
          }
          points.add(RouteCoordinate(latitude: lat, longitude: lng));
        }
      }
    }

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: distance,
      totalDurationMinutes: (durationSeconds / 60).ceil(),
      estimatedFare: _asInt(fare['taxi']) + _asInt(fare['toll']),
      transferCount: 0,
      primaryMode: '자동차',
      isFallback: false,
      routePoints: _deduplicatePoints(points),
    );
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri,
    String apiKey,
  ) async {
    final response = await _client.get(
      uri,
      headers: {
        'Authorization': 'KakaoAK $apiKey',
        'Content-Type': 'application/json',
      },
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('경로 API HTTP ${response.statusCode}: ${response.body}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('경로 API 응답 형식이 올바르지 않습니다.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  List<RouteCoordinate> _extractPublicTransitPoints(List<dynamic> steps) {
    final points = <RouteCoordinate>[];
    for (final step in steps) {
      final path = _asMap(_asMap(step)['path']);
      final coordinates = path['points'] as List<dynamic>? ?? const [];
      for (final coordinate in coordinates) {
        if (coordinate is! List || coordinate.length < 2) continue;
        final lng = (coordinate[0] as num?)?.toDouble();
        final lat = (coordinate[1] as num?)?.toDouble();
        if (lat == null || lng == null || !_validCoordinate(lat, lng)) {
          continue;
        }
        points.add(RouteCoordinate(latitude: lat, longitude: lng));
      }
    }
    return _deduplicatePoints(points);
  }

  List<RouteCoordinate> _extractPathPoints(List<dynamic> steps) {
    final points = <RouteCoordinate>[];
    for (final step in steps) {
      final path = _asMap(_asMap(step)['path']);
      final coordinates = path['points'] as List<dynamic>? ?? const [];
      for (final coordinate in coordinates) {
        if (coordinate is! List || coordinate.length < 2) continue;
        final lng = (coordinate[0] as num?)?.toDouble();
        final lat = (coordinate[1] as num?)?.toDouble();
        if (lat == null || lng == null || !_validCoordinate(lat, lng)) {
          continue;
        }
        points.add(RouteCoordinate(latitude: lat, longitude: lng));
      }
    }
    return _deduplicatePoints(points);
  }

  List<RouteCoordinate> _deduplicatePoints(List<RouteCoordinate> points) {
    final result = <RouteCoordinate>[];
    for (final point in points) {
      if (result.isEmpty ||
          result.last.latitude != point.latitude ||
          result.last.longitude != point.longitude) {
        result.add(point);
      }
    }
    return result;
  }

  String _transitTypeLabel(String type) {
    switch (type) {
      case 'BUS':
        return '버스';
      case 'SUBWAY':
        return '지하철';
      case 'BUS_AND_SUBWAY':
        return '버스 + 지하철';
      default:
        return '대중교통';
    }
  }

  TransitRouteSummary _calculateFallbackRoute(
    PlaceCandidate origin,
    PlaceCandidate destination,
    String mode,
  ) {
    final distance = _haversineMeters(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    final baseDistance = distance > 0 ? distance : 1000.0;

    double routeFactor = 1.3;
    double speedKmH = 22;
    var waitingMinutes = 6;
    var fare = 1400;

    switch (mode) {
      case '도보':
        routeFactor = 1.2;
        speedKmH = 4.2;
        waitingMinutes = 0;
        fare = 0;
        break;
      case '자동차':
        routeFactor = 1.3;
        speedKmH = 30;
        waitingMinutes = 3;
        fare = 0;
        break;
      case '자전거':
        routeFactor = 1.15;
        speedKmH = 15;
        waitingMinutes = 2;
        fare = 0;
        break;
      case '지하철':
        routeFactor = 1.25;
        speedKmH = 32;
        waitingMinutes = 5;
        fare = 1400;
        break;
      case '버스':
      case '대중교통':
      default:
        routeFactor = 1.3;
        speedKmH = 20;
        waitingMinutes = 6;
        fare = 1400;
        break;
    }

    final routeDistance = baseDistance * routeFactor;
    final travelMinutes =
        ((routeDistance / 1000 / speedKmH) * 60).ceil();
    final duration = math.max(
      mode == '도보' ? 1 : 5,
      travelMinutes + waitingMinutes,
    ).toInt();

    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: routeDistance.round(),
      totalDurationMinutes: duration,
      estimatedFare: fare,
      transferCount: 0,
      primaryMode: '$mode (거리 기반 추정)',
      isFallback: true,
      routePoints: const [],
    );
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  int _asInt(dynamic value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  String? _asNullableString(dynamic value) {
    final text = value?.toString();
    return text == null || text.isEmpty ? null : text;
  }

  bool _validPlace(PlaceCandidate place) =>
      _validCoordinate(place.latitude, place.longitude);

  bool _validCoordinate(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180 &&
      !(latitude == 0 && longitude == 0);

  bool _sameCoordinate(PlaceCandidate a, PlaceCandidate b) =>
      a.latitude == b.latitude && a.longitude == b.longitude;

  double _haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    final safeA = a.clamp(0.0, 1.0).toDouble();
    return earthRadius *
        2 *
        math.atan2(math.sqrt(safeA), math.sqrt(1 - safeA));
  }

  double _toRadians(double degree) => degree * math.pi / 180.0;

  void close() {
    _client.close();
    _searchService.close();
  }
}
