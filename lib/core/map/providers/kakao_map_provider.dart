import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/place_candidate.dart';
import '../models/transit_route_summary.dart';
import '../services/kakao_search_service.dart';
import '../services/transit_route_service.dart';

/// 지도 및 장소 검색 상태 클래스
@immutable
class KakaoMapState {
  final String query;
  final List<PlaceCandidate> searchResults;
  final PlaceCandidate? selectedOrigin;
  final PlaceCandidate? selectedDestination;
  final List<PlaceCandidate> selectedCandidates;
  final TransitRouteSummary? routeSummary;
  final bool isLoading;
  final String? errorMessage;
  final bool hasNativeKey;
  final bool hasRestKey;

  const KakaoMapState({
    this.query = '',
    this.searchResults = const [],
    this.selectedOrigin,
    this.selectedDestination,
    this.selectedCandidates = const [],
    this.routeSummary,
    this.isLoading = false,
    this.errorMessage,
    this.hasNativeKey = false,
    this.hasRestKey = false,
  });

  /// 지도에 표시될 유효한 전체 마커 목록 (출발지, 후보지, 도착지)
  List<PlaceCandidate> get activeMarkers {
    final List<PlaceCandidate> markers = [];
    if (selectedOrigin != null) markers.add(selectedOrigin!);
    markers.addAll(selectedCandidates);
    if (selectedDestination != null) markers.add(selectedDestination!);
    return markers;
  }

  /// 경로 선(Polyline)을 구성하는 지점 좌표 순서 목록
  /// (추후 실제 대중교통 상세 경로 좌표 리스트로 쉽게 교체할 수 있도록 분리)
  List<PlaceCandidate> get polylinePathPoints {
    return activeMarkers;
  }

  /// 선택된 지점들을 포함하는 카메라 중심 위도(Latitude)
  double get cameraCenterLat {
    final markers = activeMarkers;
    if (markers.isEmpty) return 37.5665; // 기본값: 서울시청
    final sum = markers.fold<double>(0.0, (prev, curr) => prev + curr.latitude);
    return sum / markers.length;
  }

  /// 선택된 지점들을 포함하는 카메라 중심 경도(Longitude)
  double get cameraCenterLng {
    final markers = activeMarkers;
    if (markers.isEmpty) return 126.9780; // 기본값: 서울시청
    final sum = markers.fold<double>(0.0, (prev, curr) => prev + curr.longitude);
    return sum / markers.length;
  }

  /// 마커 범위에 따른 권장 카메라 줌 스케일 (0.0 ~ 1.0)
  double get cameraZoomScale {
    final markers = activeMarkers;
    if (markers.length < 2) return 1.0;

    double minLat = markers.first.latitude;
    double maxLat = markers.first.latitude;
    double minLng = markers.first.longitude;
    double maxLng = markers.first.longitude;

    for (final m in markers) {
      if (m.latitude < minLat) minLat = m.latitude;
      if (m.latitude > maxLat) maxLat = m.latitude;
      if (m.longitude < minLng) minLng = m.longitude;
      if (m.longitude > maxLng) maxLng = m.longitude;
    }

    final latDiff = maxLat - minLat;
    final lngDiff = maxLng - minLng;
    final maxDiff = math.max(latDiff, lngDiff);

    if (maxDiff > 0.5) return 0.2;
    if (maxDiff > 0.2) return 0.4;
    if (maxDiff > 0.05) return 0.6;
    if (maxDiff > 0.01) return 0.8;
    return 1.0;
  }

  KakaoMapState copyWith({
    String? query,
    List<PlaceCandidate>? searchResults,
    PlaceCandidate? selectedOrigin,
    PlaceCandidate? selectedDestination,
    List<PlaceCandidate>? selectedCandidates,
    TransitRouteSummary? routeSummary,
    bool? isLoading,
    String? errorMessage,
    bool? hasNativeKey,
    bool? hasRestKey,
  }) {
    return KakaoMapState(
      query: query ?? this.query,
      searchResults: searchResults ?? this.searchResults,
      selectedOrigin: selectedOrigin ?? this.selectedOrigin,
      selectedDestination: selectedDestination ?? this.selectedDestination,
      selectedCandidates: selectedCandidates ?? this.selectedCandidates,
      routeSummary: routeSummary ?? this.routeSummary,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      hasNativeKey: hasNativeKey ?? this.hasNativeKey,
      hasRestKey: hasRestKey ?? this.hasRestKey,
    );
  }
}

/// 카카오 지도 및 장소 검색/경로 Notifier
class KakaoMapNotifier extends StateNotifier<KakaoMapState> {
  final KakaoSearchService _searchService;
  final TransitRouteService _transitService;

  KakaoMapNotifier(this._searchService, this._transitService)
      : super(KakaoMapState(
          hasNativeKey: _searchService.hasNativeAppKey,
          hasRestKey: _searchService.hasRestApiKey,
        ));

  /// 키워드 장소 검색 수행
  Future<void> searchPlaces(String query) async {
    if (query.trim().isEmpty) {
      state = state.copyWith(searchResults: [], query: query);
      return;
    }

    state = state.copyWith(isLoading: true, errorMessage: null, query: query);

    try {
      final results = await _searchService.searchKeyword(query);
      state = state.copyWith(
        searchResults: results,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceAll('Exception: ', ''),
      );
    }
  }

  /// 출발지 지정 (카메라 중심 자동 이동 유도)
  void selectOrigin(PlaceCandidate place) {
    state = state.copyWith(selectedOrigin: place);
  }

  /// 목적지 지정 (카메라 중심 자동 이동 유도)
  void selectDestination(PlaceCandidate place) {
    state = state.copyWith(selectedDestination: place);
  }

  /// 중간 지점 후보 마커 추가
  void addCandidate(PlaceCandidate place) {
    if (state.selectedCandidates.any((c) => c.id == place.id)) return;
    final updated = List<PlaceCandidate>.from(state.selectedCandidates)..add(place);
    state = state.copyWith(selectedCandidates: updated);
  }

  /// 후보 마커 제거
  void removeCandidate(String id) {
    final updated = state.selectedCandidates.where((c) => c.id != id).toList();
    state = state.copyWith(selectedCandidates: updated);
  }

  /// 대중교통 경로 요약 계산 및 폴리라인 경로 갱신
  Future<void> calculateRoute() async {
    if (state.selectedOrigin == null || state.selectedDestination == null) {
      state = state.copyWith(errorMessage: '출발지와 도착지를 모두 설정해 주세요.');
      return;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final summary = await _transitService.calculateTransitRoute(
        state.selectedOrigin!,
        state.selectedDestination!,
      );
      state = state.copyWith(
        routeSummary: summary,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '경로 계산 중 오류가 발생했습니다: $e',
      );
    }
  }

  /// 전체 선택 및 경로 초기화
  void clearAll() {
    state = state.copyWith(
      selectedOrigin: null,
      selectedDestination: null,
      selectedCandidates: [],
      routeSummary: null,
      searchResults: [],
      query: '',
    );
  }
}

/// Provider 주입
final kakaoSearchServiceProvider = Provider<KakaoSearchService>((ref) {
  return KakaoSearchService();
});

final transitRouteServiceProvider = Provider<TransitRouteService>((ref) {
  return KakaoTransitRouteService();
});

final kakaoMapProvider =
    StateNotifierProvider<KakaoMapNotifier, KakaoMapState>((ref) {
  return KakaoMapNotifier(
    ref.watch(kakaoSearchServiceProvider),
    ref.watch(transitRouteServiceProvider),
  );
});
