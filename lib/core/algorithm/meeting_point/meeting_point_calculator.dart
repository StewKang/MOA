
import 'package:flutter/foundation.dart';

import '../../map/models/place_candidate.dart';
import '../../map/services/kakao_search_service.dart';
import '../../map/services/transit_route_service.dart';
import '../../map/models/transit_route_summary.dart';

import 'meeting_point_model.dart';

/// 이동시간 기반 최적 집결지 계산 인터페이스
abstract class MeetingPointCalculator {
  Future<List<RecommendedMeetingPoint>> calculateOptimalMeetingPoints(
    List<DeparturePoint> departures,
  );

  /// 특정 장소를 집결지로 가정한 평가 결과(사용자 직접 지정용)
  Future<RecommendedMeetingPoint> evaluateMeetingPoint(
    List<DeparturePoint> departures,
    PlaceCandidate candidate, {
    bool isCustom = false,
  });
}

/// 실제 이동시간 기반 집결지 추천 알고리즘
class DefaultMeetingPointCalculator implements MeetingPointCalculator {
  final KakaoSearchService _searchService;
  final TransitRouteService _routeService;

  /// 평균 이동시간 가중치
  final double averageWeight;

  /// 최장 이동시간 가중치
  final double maximumWeight;

  final int candidateRadiusMeters;
  final int maxCandidateCount;
  final int recommendationCount;

  DefaultMeetingPointCalculator({
    KakaoSearchService? searchService,
    TransitRouteService? routeService,
    this.averageWeight = 0.5,
    this.maximumWeight = 0.5,
    this.candidateRadiusMeters = 10000,
    this.maxCandidateCount = 12,
    this.recommendationCount = 3,
  })  : _searchService = searchService ?? KakaoSearchService(),
        _routeService = routeService ?? KakaoTransitRouteService(
          searchService: searchService,
        ) {
    if (averageWeight < 0 ||
        maximumWeight < 0 ||
        averageWeight + maximumWeight <= 0) {
      throw ArgumentError('최적화 가중치가 올바르지 않습니다.');
    }
  }

  @override
  Future<List<RecommendedMeetingPoint>> calculateOptimalMeetingPoints(
    List<DeparturePoint> departures,
  ) async {
    _validateDepartures(departures);

    if (departures.length < 2) {
      throw ArgumentError('집결지 추천에는 참여자가 2명 이상 필요합니다.');
    }

    if (!_searchService.hasRestApiKey) {
      throw StateError('카카오 REST API 키를 설정해 주세요.');
    }

    final center = _calculateCenter(departures);

    // 1. 실제 장소 후보 검색
    final candidates =
        await _searchService.searchMeetingPointCandidates(
      latitude: center.latitude,
      longitude: center.longitude,
      radiusMeters: candidateRadiusMeters,
      maxResults: maxCandidateCount,
    );

    if (candidates.isEmpty) {
      throw Exception('주변에서 집결지 후보를 찾지 못했습니다.');
    }

    // 2. 각 후보지의 참여자별 이동시간 계산
    final evaluatedCandidates = <RecommendedMeetingPoint>[];

    for (final candidate in candidates) {
      try {
        // 후보지는 순차 평가해 API 요청이 한꺼번에 과도하게 발생하지 않게 한다.
        evaluatedCandidates
            .add(await evaluateMeetingPoint(departures, candidate));
      } catch (e) {
        debugPrint(
          '집결지 후보 계산 실패: ${candidate.placeName} / $e',
        );
        continue;
      }
    }

    if (evaluatedCandidates.isEmpty) {
      throw Exception(
        '이동시간을 계산할 수 있는 집결지 후보가 없습니다.',
      );
    }

    // 7. Cost가 낮은 후보부터 정렬
    evaluatedCandidates.sort((a, b) {
      final costComparison = a.cost.compareTo(b.cost);

      if (costComparison != 0) {
        return costComparison;
      }

      return a.maxTravelTimeMinutes.compareTo(
        b.maxTravelTimeMinutes,
      );
    });

    // 8. 상위 후보 반환
    return evaluatedCandidates
        .take(recommendationCount)
        .toList();
  }

  /// 지정한 한 장소를 집결지로 가정하고 참여자별 경로·비용을 계산한다.
  /// 후보 순위 계산과 사용자 직접 지정 모두 같은 평가식을 쓴다.
  @override
  Future<RecommendedMeetingPoint> evaluateMeetingPoint(
    List<DeparturePoint> departures,
    PlaceCandidate candidate, {
    bool isCustom = false,
  }) async {
    _validateDepartures(departures);

    // 한 후보지에 대한 참여자별 경로 요청은 병렬 처리한다.
    final participantResults = await Future.wait(
      departures.map((departure) async {
        final origin = PlaceCandidate(
          id: departure.userId,
          placeName: departure.locationName.isEmpty
              ? departure.userName
              : departure.locationName,
          latitude: departure.latitude,
          longitude: departure.longitude,
        );

        final route = await _routeService.calculateRouteForMode(
          origin: origin,
          destination: candidate,
          transportMode: departure.transportMode,
        );

        return _convertParticipantResult(departure, route);
      }),
    );

    // 평균/최장 이동시간
    final totalTime = participantResults.fold<int>(
      0,
      (sum, result) => sum + result.travelTimeMinutes,
    );
    final averageTime = totalTime / participantResults.length;
    final maximumTime = participantResults
        .map((result) => result.travelTimeMinutes)
        .reduce((a, b) => a > b ? a : b);

    // 가중치 정규화 + 목적함수
    final weightSum = averageWeight + maximumWeight;
    final cost = (averageWeight / weightSum) * averageTime +
        (maximumWeight / weightSum) * maximumTime;

    final fallbackCount = participantResults.where((e) => e.isFallback).length;

    return RecommendedMeetingPoint(
      locationName: candidate.placeName,
      address: candidate.displayAddress,
      latitude: candidate.latitude,
      longitude: candidate.longitude,
      averageTravelTimeMinutes: averageTime,
      maxTravelTimeMinutes: maximumTime,
      cost: cost,
      participantTimes: participantResults,
      isCustom: isCustom,
      description: fallbackCount == 0
          ? '모든 참여자의 실제 경로 데이터를 이용해 계산했습니다.'
          : '$fallbackCount명의 이동시간이 거리 기반 추정값으로 계산되었습니다.',
    );
  }

  /// 참여자별 경로 결과를 알고리즘 출력 모델로 변환
  ParticipantTravelTime _convertParticipantResult(
    DeparturePoint departure,
    TransitRouteSummary route,
  ) {
    return ParticipantTravelTime(
      userId: departure.userId,
      userName: departure.userName,
      transportMode: departure.transportMode,
      travelTimeMinutes: route.totalDurationMinutes,
      distanceMeters: route.totalDistanceMeters,
      transferCount: route.transferCount,
      isFallback: route.isFallback,
      routePoints: route.routePoints
          .map(
            (point) => MeetingPointCoordinate(
              latitude: point.latitude,
              longitude: point.longitude,
            ),
          )
          .toList(),
    );
  }

  /// 참여자 출발 좌표의 중심 계산
  MeetingPointCoordinate _calculateCenter(
    List<DeparturePoint> departures,
  ) {
    double totalLatitude = 0;
    double totalLongitude = 0;

    for (final departure in departures) {
      totalLatitude += departure.latitude;
      totalLongitude += departure.longitude;
    }

    return MeetingPointCoordinate(
      latitude: totalLatitude / departures.length,
      longitude: totalLongitude / departures.length,
    );
  }

  /// 입력 데이터 검증
  void _validateDepartures(List<DeparturePoint> departures) {
    if (departures.isEmpty) {
      throw ArgumentError('참여자 정보가 없습니다.');
    }

    final userIds = <String>{};

    for (final departure in departures) {
      if (departure.userId.trim().isEmpty) {
        throw ArgumentError('참여자 ID가 비어 있습니다.');
      }

      if (!userIds.add(departure.userId)) {
        throw ArgumentError('중복된 참여자 ID가 있습니다.');
      }

      if (!departure.latitude.isFinite ||
          !departure.longitude.isFinite ||
          departure.latitude < -90 ||
          departure.latitude > 90 ||
          departure.longitude < -180 ||
          departure.longitude > 180 ||
          (departure.latitude == 0 &&
              departure.longitude == 0)) {
        throw ArgumentError(
          '${departure.userName}의 출발 좌표가 올바르지 않습니다.',
        );
      }
    }
  }
}
