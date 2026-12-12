import 'package:flutter_test/flutter_test.dart';
import 'package:moa/core/algorithm/meeting_point/meeting_point_calculator.dart';
import 'package:moa/core/algorithm/meeting_point/meeting_point_model.dart';
import 'package:moa/core/map/models/place_candidate.dart';
import 'package:moa/core/map/models/transit_route_summary.dart';
import 'package:moa/core/map/services/kakao_search_service.dart';
import 'package:moa/core/map/services/transit_route_service.dart';

class _FakeSearchService extends KakaoSearchService {
  @override
  bool get hasRestApiKey => true;

  @override
  Future<List<PlaceCandidate>> searchMeetingPointCandidates({
    required double latitude,
    required double longitude,
    int radiusMeters = 10000,
    int maxResults = 30,
    int maxPagesPerKeyword = 2,
  }) async {
    return const [
      PlaceCandidate(
        id: 'a',
        placeName: '후보 A',
        addressName: '주소 A',
        latitude: 37.50,
        longitude: 126.90,
      ),
      PlaceCandidate(
        id: 'b',
        placeName: '후보 B',
        addressName: '주소 B',
        latitude: 37.51,
        longitude: 126.91,
      ),
    ];
  }
}

class _FakeRouteService implements TransitRouteService {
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

  @override
  Future<TransitRouteSummary> calculateRouteForMode({
    required PlaceCandidate origin,
    required PlaceCandidate destination,
    required String transportMode,
  }) async {
    final minutes = destination.id == 'a' ? 30 : 20;
    return TransitRouteSummary(
      origin: origin,
      destination: destination,
      totalDistanceMeters: minutes * 100,
      totalDurationMinutes: minutes,
      primaryMode: transportMode,
      isFallback: false,
    );
  }
}

void main() {
  group('Meeting point models', () {
    test('DeparturePoint JSON round trip', () {
      final original = DeparturePoint(
        userId: 'u1',
        userName: '연우',
        locationName: '인천터미널',
        latitude: 37.45,
        longitude: 126.70,
        transportMode: '자동차',
        departureTime: DateTime.parse('2026-12-13T09:00:00'),
      );

      final restored = DeparturePoint.fromJson(original.toJson());

      expect(restored.userId, original.userId);
      expect(restored.locationName, original.locationName);
      expect(restored.transportMode, original.transportMode);
      expect(restored.latitude, original.latitude);
    });

    test('TransitRouteSummary stores route coordinates', () {
      const original = TransitRouteSummary(
        origin: PlaceCandidate(
          id: 'origin',
          placeName: '출발',
          latitude: 37.4,
          longitude: 126.7,
        ),
        destination: PlaceCandidate(
          id: 'destination',
          placeName: '도착',
          latitude: 37.5,
          longitude: 126.8,
        ),
        totalDistanceMeters: 1200,
        totalDurationMinutes: 18,
        routePoints: [
          RouteCoordinate(latitude: 37.4, longitude: 126.7),
          RouteCoordinate(latitude: 37.5, longitude: 126.8),
        ],
      );

      final restored = TransitRouteSummary.fromJson(original.toJson());

      expect(restored.totalDurationMinutes, 18);
      expect(restored.routePoints, hasLength(2));
      expect(restored.routePoints.last.latitude, 37.5);
    });
  });

  test('calculator ranks lower travel-time candidates first', () async {
    final calculator = DefaultMeetingPointCalculator(
      searchService: _FakeSearchService(),
      routeService: _FakeRouteService(),
      recommendationCount: 2,
    );

    final results = await calculator.calculateOptimalMeetingPoints([
      const DeparturePoint(
        userId: 'u1',
        userName: 'A',
        latitude: 37.40,
        longitude: 126.70,
        transportMode: '도보',
      ),
      const DeparturePoint(
        userId: 'u2',
        userName: 'B',
        latitude: 37.60,
        longitude: 126.90,
        transportMode: '자동차',
      ),
    ]);

    expect(results, hasLength(2));
    expect(results.first.locationName, '후보 B');
    expect(results.first.averageTravelTimeMinutes, 20);
    expect(results.first.participantTimes, hasLength(2));
  });
}
