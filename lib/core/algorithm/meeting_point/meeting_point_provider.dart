
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'meeting_point_calculator.dart';
import 'meeting_point_model.dart';
import 'data/meeting_point_repository.dart';
import '../../map/providers/kakao_map_provider.dart';

@immutable
class MeetingPointState {
  final List<DeparturePoint> departures;
  final List<RecommendedMeetingPoint> recommendations;
  final RecommendedMeetingPoint? selectedPoint;
  final bool isLoading;
  final String? errorMessage;
  final String? savedResultId;

  const MeetingPointState({
    this.departures = const [],
    this.recommendations = const [],
    this.selectedPoint,
    this.isLoading = false,
    this.errorMessage,
    this.savedResultId,
  });

  MeetingPointState copyWith({
    List<DeparturePoint>? departures,
    List<RecommendedMeetingPoint>? recommendations,
    RecommendedMeetingPoint? selectedPoint,
    bool? isLoading,
    String? errorMessage,
    bool clearSelectedPoint = false,
    bool clearError = false,
    String? savedResultId,
    bool clearSavedResultId = false,
  }) {
    return MeetingPointState(
      departures: departures ?? this.departures,
      recommendations: recommendations ?? this.recommendations,
      selectedPoint:
          clearSelectedPoint ? null : selectedPoint ?? this.selectedPoint,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      savedResultId:
          clearSavedResultId ? null : savedResultId ?? this.savedResultId,
    );
  }
}

class MeetingPointNotifier extends StateNotifier<MeetingPointState> {
  final MeetingPointCalculator _calculator;
  final MeetingPointRepository _repository;

  MeetingPointNotifier(this._calculator, this._repository)
      : super(const MeetingPointState());

  void addDeparture(DeparturePoint departure) {
    if (state.departures.any((item) => item.userId == departure.userId)) {
      state = state.copyWith(errorMessage: '이미 등록된 참여자입니다.');
      return;
    }

    state = state.copyWith(
      departures: [...state.departures, departure],
      recommendations: const [],
      clearSelectedPoint: true,
      clearError: true,
      clearSavedResultId: true,
    );
  }

  void removeDeparture(String userId) {
    state = state.copyWith(
      departures:
          state.departures.where((item) => item.userId != userId).toList(),
      recommendations: const [],
      clearSelectedPoint: true,
      clearError: true,
      clearSavedResultId: true,
    );
  }

  void selectPoint(RecommendedMeetingPoint point) {
    state = state.copyWith(
      selectedPoint: point,
      clearError: true,
    );
  }

  Future<void> calculate() async {
    if (state.departures.length < 2) {
      state = state.copyWith(errorMessage: '참여자를 최소 2명 등록해 주세요.');
      return;
    }

    state = state.copyWith(
      isLoading: true,
      recommendations: const [],
      clearSelectedPoint: true,
      clearError: true,
      clearSavedResultId: true,
    );

    try {
      final result = await _calculator.calculateOptimalMeetingPoints(
        List<DeparturePoint>.unmodifiable(state.departures),
      );

      if (result.isEmpty) {
        throw Exception('추천 가능한 집결지를 찾지 못했습니다.');
      }

      state = state.copyWith(
        recommendations: result,
        selectedPoint: result.first,
        isLoading: false,
      );
    } catch (error) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<String> saveCurrent({String? travelId}) async {
    if (state.recommendations.isEmpty || state.departures.isEmpty) {
      throw StateError('먼저 집결지 추천을 계산해 주세요.');
    }

    final selectedIndex = state.recommendations.indexWhere(
      (point) => identical(point, state.selectedPoint),
    );

    final id = await _repository.save(
      departures: state.departures,
      recommendations: state.recommendations,
      selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
      travelId: travelId,
    );

    state = state.copyWith(savedResultId: id);
    return id;
  }

  Future<List<Map<String, Object?>>> loadSaved({String? travelId}) {
    return _repository.list(travelId: travelId);
  }

  Future<void> restoreSaved(String id) async {
    final saved = await _repository.getById(id);

    if (saved == null) {
      throw StateError('저장된 집결지 결과를 찾을 수 없습니다.');
    }

    final index = saved.recommendations.isEmpty
        ? 0
        : saved.selectedIndex
            .clamp(0, saved.recommendations.length - 1)
            .toInt();

    state = MeetingPointState(
      departures: saved.departures,
      recommendations: saved.recommendations,
      selectedPoint: saved.recommendations.isEmpty
          ? null
          : saved.recommendations[index],
      isLoading: false,
    );
  }

  void clear() {
    state = const MeetingPointState();
  }
}

final meetingPointCalculatorProvider =
    Provider<MeetingPointCalculator>((ref) {
  final searchService = ref.watch(kakaoSearchServiceProvider);
  final routeService = ref.watch(transitRouteServiceProvider);

  return DefaultMeetingPointCalculator(
    searchService: searchService,
    routeService: routeService,
  );
});

final meetingPointProvider =
    StateNotifierProvider<MeetingPointNotifier, MeetingPointState>((ref) {
  return MeetingPointNotifier(
    ref.watch(meetingPointCalculatorProvider),
    MeetingPointRepository(),
  );
});
