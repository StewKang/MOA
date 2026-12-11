import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/place_candidate.dart';

/// 카카오 로컬 REST API 키워드 및 주소 검색 서비스
class KakaoSearchService {
  /// --dart-define=KAKAO_REST_API_KEY=your_key 환경변수로 주입받는 REST API 키
  static const String restApiKey = String.fromEnvironment(
    'KAKAO_REST_API_KEY',
    defaultValue: '02837d6bc7135c2b2a2cdb21dab3ea57',
  );

  /// --dart-define=KAKAO_NATIVE_APP_KEY=your_key 환경변수로 주입받는 네이티브 앱 키
  static const String nativeAppKey = String.fromEnvironment(
    'KAKAO_NATIVE_APP_KEY',
    defaultValue: 'f4814682b38e4dc2b6b238a076c63c06',
  );

  /// REST API 키 유효 여부
  bool get hasRestApiKey => restApiKey.isNotEmpty;

  /// 네이티브 앱 키 유효 여부
  bool get hasNativeAppKey => nativeAppKey.isNotEmpty;

  /// 키워드 장소 검색 API 호출 (https://dapi.kakao.com/v2/local/search/keyword.json)
  Future<List<PlaceCandidate>> searchKeyword(String query, {double? lat, double? lng}) async {
    if (!hasRestApiKey) {
      throw Exception('KAKAO_REST_API_KEY가 주입되지 않았습니다. --dart-define=KAKAO_REST_API_KEY=... 설정을 확인해 주세요.');
    }

    if (query.trim().isEmpty) return [];

    final uri = Uri.parse(
      'https://dapi.kakao.com/v2/local/search/keyword.json',
    ).replace(queryParameters: {
      'query': query,
      if (lat != null && lng != null) ...{
        'y': lat.toString(),
        'x': lng.toString(),
        'radius': '20000', // 20km
      },
    });

    final response = await http.get(
      uri,
      headers: {'Authorization': 'KakaoAK $restApiKey'},
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body) as Map<String, dynamic>;
      final documents = data['documents'] as List<dynamic>? ?? [];
      return documents
          .map((doc) => PlaceCandidate.fromJson(doc as Map<String, dynamic>))
          .toList();
    } else {
      throw Exception('카카오 장소 검색 실패 (Status Code: ${response.statusCode})');
    }
  }

  /// 주소 검색 API 호출 (https://dapi.kakao.com/v2/local/search/address.json)
  Future<List<PlaceCandidate>> searchAddress(String address) async {
    if (!hasRestApiKey) {
      throw Exception('KAKAO_REST_API_KEY가 주입되지 않았습니다.');
    }

    if (address.trim().isEmpty) return [];

    final uri = Uri.parse(
      'https://dapi.kakao.com/v2/local/search/address.json',
    ).replace(queryParameters: {'query': address});

    final response = await http.get(
      uri,
      headers: {'Authorization': 'KakaoAK $restApiKey'},
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body) as Map<String, dynamic>;
      final documents = data['documents'] as List<dynamic>? ?? [];

      return documents.map((doc) {
        final addressData = doc as Map<String, dynamic>;
        final addressName = addressData['address_name'] as String? ?? '';
        final x = addressData['x'] as String? ?? '0';
        final y = addressData['y'] as String? ?? '0';

        return PlaceCandidate(
          id: 'addr_${addressName.hashCode}',
          placeName: addressName,
          addressName: addressName,
          latitude: double.tryParse(y) ?? 0.0,
          longitude: double.tryParse(x) ?? 0.0,
        );
      }).toList();
    } else {
      throw Exception('카카오 주소 검색 실패 (Status Code: ${response.statusCode})');
    }
  }
}
