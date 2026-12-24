import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../models/nearby_place.dart';
import '../models/place_candidate.dart';

/// 카카오 로컬 REST API 장소 검색 서비스.
/// 기존 팀에서 사용하던 키와 기존 검색 메서드는 유지하고,
/// 집결지 후보 검색 기능을 추가한다.
class KakaoSearchService {
  static const String restApiKey = String.fromEnvironment(
    'KAKAO_REST_API_KEY',
    defaultValue: '02837d6bc7135c2b2a2cdb21dab3ea57',
  );

  static const String nativeAppKey = String.fromEnvironment(
    'KAKAO_NATIVE_APP_KEY',
    defaultValue: 'f4814682b38e4dc2b6b238a076c63c06',
  );

  static const String _keywordUrl =
      'https://dapi.kakao.com/v2/local/search/keyword.json';
  static const String _addressUrl =
      'https://dapi.kakao.com/v2/local/search/address.json';
  static const Duration _timeout = Duration(seconds: 12);

  final http.Client _client;

  KakaoSearchService({http.Client? client})
      : _client = client ?? http.Client();

  bool get hasRestApiKey => restApiKey.isNotEmpty;
  bool get hasNativeAppKey => nativeAppKey.isNotEmpty;

  void _validateApiKey() {
    if (!hasRestApiKey) {
      throw StateError('KAKAO_REST_API_KEY가 설정되지 않았습니다.');
    }
  }

  /// 기존 키워드 장소 검색 API.
  Future<List<PlaceCandidate>> searchKeyword(
    String query, {
    double? lat,
    double? lng,
  }) async {
    _validateApiKey();
    if (query.trim().isEmpty) return const [];

    final documents = await _requestKeyword(
      query: query.trim(),
      latitude: lat,
      longitude: lng,
      page: 1,
    );
    return _parsePlaces(documents);
  }

  /// 기존 주소 검색 API.
  Future<List<PlaceCandidate>> searchAddress(String address) async {
    _validateApiKey();
    if (address.trim().isEmpty) return const [];

    final uri = Uri.parse(_addressUrl).replace(
      queryParameters: {'query': address.trim()},
    );
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'KakaoAK $restApiKey'},
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception(
        '카카오 주소 검색 실패 (HTTP ${response.statusCode})',
      );
    }

    final data = _decodeResponse(response.body);
    final documents = data['documents'] as List<dynamic>? ?? const [];
    final results = <PlaceCandidate>[];

    for (final item in documents) {
      if (item is! Map) continue;
      final json = Map<String, dynamic>.from(item);
      final addressName = json['address_name']?.toString() ?? '';
      final x = double.tryParse(json['x']?.toString() ?? '');
      final y = double.tryParse(json['y']?.toString() ?? '');
      if (x == null || y == null || !_isValidCoordinate(y, x)) continue;

      results.add(
        PlaceCandidate(
          id: 'addr_${addressName.hashCode}',
          placeName: addressName,
          addressName: addressName,
          latitude: y,
          longitude: x,
        ),
      );
    }
    return results;
  }

  /// 참여자 출발지 중심 반경에서 집결지 후보(역/터미널 등)를 수집한다.
  /// 여기서는 후보를 수집할 뿐, 최종 순위는 MeetingPointCalculator가 계산한다.
  Future<List<PlaceCandidate>> searchMeetingPointCandidates({
    required double latitude,
    required double longitude,
    int radiusMeters = 10000,
    int maxResults = 30,
    int maxPagesPerKeyword = 2,
  }) async {
    _validateApiKey();

    if (!_isValidCoordinate(latitude, longitude)) {
      throw ArgumentError('집결지 검색 중심 좌표가 올바르지 않습니다.');
    }
    if (maxResults <= 0) return const [];

    final radius = radiusMeters.clamp(1000, 20000).toInt();
    final pages = maxPagesPerKeyword.clamp(1, 3).toInt();
    const keywords = <String>[
      '지하철역',
      '기차역',
      '버스터미널',
      '환승센터',
      '버스정류장',
    ];

    final unique = <String, PlaceCandidate>{};
    final errors = <String>[];

    for (final keyword in keywords) {
      for (var page = 1; page <= pages; page++) {
        try {
          final response = await _requestKeywordResponse(
            query: keyword,
            latitude: latitude,
            longitude: longitude,
            radius: radius,
            page: page,
            sort: 'distance',
          );
          final documents = response['documents'] as List<dynamic>? ?? const [];
          final meta = response['meta'] as Map<String, dynamic>? ?? const {};
          for (final place in _parsePlaces(documents)) {
            final distance = _distanceMeters(
              latitude,
              longitude,
              place.latitude,
              place.longitude,
            );
            if (distance > radius) continue;
            final key = place.id.isNotEmpty
                ? place.id
                : '${place.latitude.toStringAsFixed(6)}_${place.longitude.toStringAsFixed(6)}';
            unique.putIfAbsent(key, () => place);
          }

          final isEnd = meta['is_end'] == true;
          if (isEnd || documents.length < 15 || unique.length >= maxResults) {
            break;
          }
        } catch (error) {
          errors.add('$keyword: $error');
          break;
        }
      }
      if (unique.length >= maxResults) break;
    }

    if (unique.isEmpty && errors.isNotEmpty) {
      throw Exception('집결지 후보 검색 실패: ${errors.join('; ')}');
    }

    final results = unique.values.toList()
      ..sort((a, b) {
        return _distanceMeters(latitude, longitude, a.latitude, a.longitude)
            .compareTo(
          _distanceMeters(latitude, longitude, b.latitude, b.longitude),
        );
      });
    return results.take(maxResults).toList();
  }

  static const String _categoryUrl =
      'https://dapi.kakao.com/v2/local/search/category.json';

  /// 지점 주변의 추천 장소(음식점 FD6 / 명소 AT4 / 카페 CE7)를 카테고리별로 고루 섞어 최대 [maxResults]개 반환한다.
  /// 카테고리 일부가 실패하거나 비어 있어도 나머지로 채운다.
  Future<List<NearbyPlace>> searchNearbyRecommendations({
    required double latitude,
    required double longitude,
    int radiusMeters = 1000,
    int maxResults = 5,
  }) async {
    _validateApiKey();
    if (!_isValidCoordinate(latitude, longitude)) {
      throw ArgumentError('주변 검색 좌표가 올바르지 않습니다.');
    }

    const categories = <(String, String)>[
      ('FD6', '음식점'),
      ('AT4', '명소'),
      ('CE7', '카페'),
    ];
    final errors = <String>[];

    final perCategory = await Future.wait(categories.map((category) async {
      try {
        final response = await _requestCategoryResponse(
          code: category.$1,
          latitude: latitude,
          longitude: longitude,
          radius: radiusMeters,
        );
        final docs = response['documents'] as List<dynamic>? ?? const [];
        return _parsePlaces(docs).map((place) {
          return NearbyPlace(
            place: place,
            categoryLabel: category.$2,
            distanceMeters: _distanceMeters(
              latitude,
              longitude,
              place.latitude,
              place.longitude,
            ).round(),
          );
        }).toList();
      } catch (error) {
        errors.add('${category.$2}: $error');
        return <NearbyPlace>[];
      }
    }));

    if (perCategory.every((list) => list.isEmpty) && errors.isNotEmpty) {
      throw Exception('주변 장소 검색 실패: ${errors.join('; ')}');
    }

    // 카테고리 라운드로빈(음식점 -> 명소 -> 카페 -> ...)으로 중복 없이 채운다.
    final picked = <NearbyPlace>[];
    final seen = <String>{};
    var round = 0;
    while (picked.length < maxResults &&
        perCategory.any((list) => round < list.length)) {
      for (final list in perCategory) {
        if (picked.length >= maxResults) break;
        if (round >= list.length) continue;
        final item = list[round];
        final key = item.place.id.isNotEmpty
            ? item.place.id
            : '${item.place.latitude}_${item.place.longitude}';
        if (seen.add(key)) picked.add(item);
      }
      round++;
    }
    return picked;
  }

  Future<Map<String, dynamic>> _requestCategoryResponse({
    required String code,
    required double latitude,
    required double longitude,
    required int radius,
  }) async {
    final uri = Uri.parse(_categoryUrl).replace(queryParameters: {
      'category_group_code': code,
      'x': longitude.toString(),
      'y': latitude.toString(),
      'radius': radius.clamp(100, 20000).toString(),
      'size': '15',
      'sort': 'accuracy',
    });
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'KakaoAK $restApiKey'},
    ).timeout(_timeout);
    if (response.statusCode != 200) {
      throw Exception('카카오 카테고리 검색 실패 (HTTP ${response.statusCode})');
    }
    return _decodeResponse(response.body);
  }

  Future<List<dynamic>> _requestKeyword({
    required String query,
    double? latitude,
    double? longitude,
    int? radius,
    required int page,
    String sort = 'accuracy',
  }) async {
    final response = await _requestKeywordResponse(
      query: query,
      latitude: latitude,
      longitude: longitude,
      radius: radius,
      page: page,
      sort: sort,
    );
    return response['documents'] as List<dynamic>? ?? const [];
  }

  Future<Map<String, dynamic>> _requestKeywordResponse({
    required String query,
    double? latitude,
    double? longitude,
    int? radius,
    required int page,
    String sort = 'accuracy',
  }) async {
    final parameters = <String, String>{
      'query': query,
      'page': page.toString(),
      'size': '15',
      'sort': sort,
    };
    if (latitude != null && longitude != null) {
      parameters.addAll({
        'y': latitude.toString(),
        'x': longitude.toString(),
        'radius': (radius ?? 20000).toString(),
      });
    }

    final uri = Uri.parse(_keywordUrl).replace(queryParameters: parameters);
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'KakaoAK $restApiKey'},
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('카카오 장소 검색 실패 (HTTP ${response.statusCode})');
    }
    return _decodeResponse(response.body);
  }

  List<PlaceCandidate> _parsePlaces(List<dynamic> documents) {
    final results = <PlaceCandidate>[];
    for (final item in documents) {
      if (item is! Map) continue;
      final place = PlaceCandidate.fromJson(
        Map<String, dynamic>.from(item),
      );
      if (_isValidCoordinate(place.latitude, place.longitude)) {
        results.add(place);
      }
    }
    return results;
  }

  Map<String, dynamic> _decodeResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('카카오 API 응답 형식이 올바르지 않습니다.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  bool _isValidCoordinate(double latitude, double longitude) {
    return latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180 &&
        !(latitude == 0 && longitude == 0);
  }

  double _distanceMeters(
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

  void close() => _client.close();
}
