import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/algorithm/meeting_point/meeting_point_model.dart';
import '../../../core/algorithm/meeting_point/meeting_point_provider.dart';
import '../../../core/map/models/place_candidate.dart';
import '../../../core/map/services/kakao_search_service.dart';
import '../../../core/map/widgets/kakao_map_view_widget.dart';
import 'package:moa/features/travel_plan/presentation/providers/travel_plan_provider.dart';

class MeetingPointScreen extends ConsumerStatefulWidget {
  const MeetingPointScreen({super.key});

  @override
  ConsumerState<MeetingPointScreen> createState() => _MeetingPointScreenState();
}

class _MeetingPointScreenState extends ConsumerState<MeetingPointScreen> {
  final _nameController = TextEditingController();
  final _locationController = TextEditingController();
  final _searchService = KakaoSearchService();

  String _transportMode = '대중교통';
  bool _isSearching = false;
  List<PlaceCandidate> _searchResults = const [];
  PlaceCandidate? _selectedDeparturePlace;
  String? _searchError;
  String? _selectedTravelId;
  bool _isSavingToSchedule = false;

  @override
  void dispose() {
    _nameController.dispose();
    _locationController.dispose();
    _searchService.close();
    super.dispose();
  }

  Future<void> _searchLocation() async {
    final query = _locationController.text.trim();
    if (query.isEmpty) {
      setState(() => _searchError = '출발 장소를 입력해 주세요.');
      return;
    }

    setState(() {
      _isSearching = true;
      _searchError = null;
      _searchResults = const [];
      _selectedDeparturePlace = null;
    });

    try {
      final results = await _searchService.searchKeyword(query);
      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _isSearching = false;
        if (results.isEmpty) _searchError = '검색 결과가 없습니다. 다른 검색어를 입력해 주세요.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _searchError = '장소 검색에 실패했습니다: $error';
      });
    }
  }

  void _addDeparture() {
    final name = _nameController.text.trim();
    final place = _selectedDeparturePlace;

    if (name.isEmpty) {
      setState(() => _searchError = '참여자 이름을 입력해 주세요.');
      return;
    }
    if (place == null) {
      setState(() => _searchError = '검색 결과에서 출발 장소를 선택해 주세요.');
      return;
    }

    ref.read(meetingPointProvider.notifier).addDeparture(
          DeparturePoint(
            userId: DateTime.now().microsecondsSinceEpoch.toString(),
            userName: name,
            locationName: place.placeName,
            latitude: place.latitude,
            longitude: place.longitude,
            transportMode: _transportMode,
          ),
        );

    setState(() {
      _nameController.clear();
      _locationController.clear();
      _searchResults = const [];
      _selectedDeparturePlace = null;
      _searchError = null;
    });
  }

  PlaceCandidate _placeFromDeparture(DeparturePoint departure) {
    return PlaceCandidate(
      id: departure.userId,
      placeName: '${departure.userName} 출발',
      addressName: departure.locationName,
      latitude: departure.latitude,
      longitude: departure.longitude,
    );
  }

  PlaceCandidate _placeFromRecommendation(RecommendedMeetingPoint point) {
    return PlaceCandidate(
      id: 'meeting_${point.latitude}_${point.longitude}',
      placeName: point.locationName,
      addressName: point.address,
      latitude: point.latitude,
      longitude: point.longitude,
    );
  }

  List<List<PlaceCandidate>> _buildRouteLines(
    RecommendedMeetingPoint? selected,
  ) {
    if (selected == null) return const [];
    return selected.participantTimes
        .where((item) => item.routePoints.length >= 2)
        .map((item) {
      return item.routePoints
          .map(
            (point) => PlaceCandidate(
              id: '${item.userId}_${point.latitude}_${point.longitude}',
              placeName: item.userName,
              latitude: point.latitude,
              longitude: point.longitude,
            ),
          )
          .toList();
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(meetingPointProvider);
    final travelPlanState = ref.watch(travelPlanProvider);
    final availablePlans = travelPlanState.allPlans;
    final selectedTravelId = availablePlans.any((plan) => plan.travelId == _selectedTravelId)
        ? _selectedTravelId
        : null;
    final selected = state.selectedPoint;
    final departures = state.departures;

    final allLatitudes = <double>[
      ...departures.map((item) => item.latitude),
      if (selected != null) selected.latitude,
    ];
    final allLongitudes = <double>[
      ...departures.map((item) => item.longitude),
      if (selected != null) selected.longitude,
    ];

    final centerLat = allLatitudes.isEmpty
        ? 37.5665
        : allLatitudes.reduce((a, b) => a + b) / allLatitudes.length;
    final centerLng = allLongitudes.isEmpty
        ? 126.9780
        : allLongitudes.reduce((a, b) => a + b) / allLongitudes.length;

    final latRange = allLatitudes.isEmpty
        ? 0.0
        : allLatitudes.reduce((a, b) => a > b ? a : b) -
            allLatitudes.reduce((a, b) => a < b ? a : b);
    final lngRange = allLongitudes.isEmpty
        ? 0.0
        : allLongitudes.reduce((a, b) => a > b ? a : b) -
            allLongitudes.reduce((a, b) => a < b ? a : b);
    final maxRange = latRange > lngRange ? latRange : lngRange;
    final zoomScale = maxRange > 0.5
        ? 0.2
        : maxRange > 0.2
            ? 0.4
            : maxRange > 0.05
                ? 0.6
                : maxRange > 0.01
                    ? 0.8
                    : 1.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('중간 집결지 추천'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        actions: [
          IconButton(
            tooltip: '초기화',
            onPressed: () => ref.read(meetingPointProvider.notifier).clear(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '참여자 출발지 등록',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: '참여자 이름',
                      hintText: '예: 연우',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _locationController,
                    onSubmitted: (_) => _searchLocation(),
                    decoration: InputDecoration(
                      labelText: '출발 장소 검색',
                      hintText: '예: 인천터미널, 부평역',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: _isSearching ? null : _searchLocation,
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _transportMode,
                    decoration: const InputDecoration(
                      labelText: '이동수단',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: '대중교통',
                        child: Text('대중교통'),
                      ),
                      DropdownMenuItem(value: '버스', child: Text('버스')),
                      DropdownMenuItem(value: '지하철', child: Text('지하철')),
                      DropdownMenuItem(value: '자동차', child: Text('자동차')),
                      DropdownMenuItem(value: '도보', child: Text('도보')),
                      DropdownMenuItem(value: '자전거', child: Text('자전거')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _transportMode = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isSearching ? null : _searchLocation,
                      icon: const Icon(Icons.place_outlined),
                      label: const Text('출발 장소 검색'),
                    ),
                  ),
                  if (_isSearching)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_searchError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _searchError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  if (_searchResults.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text('검색 결과에서 출발 장소를 선택하세요.'),
                    ..._searchResults.take(6).map((place) {
                      final isSelected = _selectedDeparturePlace?.id == place.id;
                      return RadioListTile<String>(
                        value: place.id,
                        groupValue: _selectedDeparturePlace?.id,
                        onChanged: (_) {
                          setState(() => _selectedDeparturePlace = place);
                        },
                        title: Text(place.placeName),
                        subtitle: Text(place.displayAddress),
                        selected: isSelected,
                        contentPadding: EdgeInsets.zero,
                      );
                    }),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _addDeparture,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('참여자 추가'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '참여자 목록 (${departures.length}명)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      TextButton(
                        onPressed: departures.isEmpty
                            ? null
                            : () => ref.read(meetingPointProvider.notifier).clear(),
                        child: const Text('전체 삭제'),
                      ),
                    ],
                  ),
                  if (departures.isEmpty)
                    const Text('참여자의 이름과 출발 장소를 등록해 주세요.')
                  else
                    ...departures.map(
                      (departure) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          child: Icon(Icons.person),
                        ),
                        title: Text(departure.userName),
                        subtitle: Text(
                          '${departure.locationName} · ${departure.transportMode}',
                        ),
                        trailing: IconButton(
                          tooltip: '삭제',
                          onPressed: () => ref
                              .read(meetingPointProvider.notifier)
                              .removeDeparture(departure.userId),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: state.isLoading || departures.length < 2
                          ? null
                          : () => ref
                              .read(meetingPointProvider.notifier)
                              .calculate(),
                      icon: state.isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome),
                      label: Text(
                        state.isLoading ? '최적 집결지 계산 중...' : '최적 집결지 찾기',
                      ),
                    ),
                  ),
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      state.errorMessage!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (state.recommendations.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              '추천 집결지 TOP ${state.recommendations.length}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (var index = 0; index < state.recommendations.length; index++)
              _RecommendationCard(
                rank: index + 1,
                point: state.recommendations[index],
                selected: selected == state.recommendations[index],
                onTap: () => ref
                    .read(meetingPointProvider.notifier)
                    .selectPoint(state.recommendations[index]),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '선택한 집결지를 여행 일정에 저장',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedTravelId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '저장할 여행 일정',
                        border: OutlineInputBorder(),
                      ),
                      hint: const Text('여행 일정을 선택해 주세요.'),
                      items: availablePlans.map((plan) {
                        return DropdownMenuItem<String>(
                          value: plan.travelId,
                          child: Text(
                            plan.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: _isSavingToSchedule
                          ? null
                          : (value) => setState(() => _selectedTravelId = value),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: selected == null ||
                                selectedTravelId == null ||
                                _isSavingToSchedule
                            ? null
                            : () async {
                                setState(() => _isSavingToSchedule = true);
                                try {
                                  await ref
                                      .read(travelPlanProvider.notifier)
                                      .saveMeetingPointToSchedule(
                                        travelId: selectedTravelId,
                                        point: selected,
                                      );
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('집결지를 여행 일정 첫째 날에 저장했습니다.'),
                                    ),
                                  );
                                } catch (error) {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('일정 저장 실패: $error'),
                                      backgroundColor:
                                          Theme.of(context).colorScheme.error,
                                    ),
                                  );
                                } finally {
                                  if (mounted) {
                                    setState(() => _isSavingToSchedule = false);
                                  }
                                }
                              },
                        icon: _isSavingToSchedule
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.event_available),
                        label: Text(
                          _isSavingToSchedule ? '일정에 저장 중...' : '선택한 집결지를 일정에 추가',
                        ),
                      ),
                    ),
                    if (availablePlans.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '저장할 여행 일정이 없습니다. 먼저 여행 일정을 만들어 주세요.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '첫째 날 09:00부터 빈 시간대를 찾아 1시간 일정으로 자동 배정합니다.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            if (selected != null) ...[
              const SizedBox(height: 12),
              Text(
                '선택한 집결지 지도 및 참여자별 경로',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              KakaoMapViewWidget(
                candidates: departures.map(_placeFromDeparture).toList(),
                destination: _placeFromRecommendation(selected),
                routeLines: _buildRouteLines(selected),
                centerLat: centerLat,
                centerLng: centerLng,
                zoomScale: zoomScale,
              ),
              const SizedBox(height: 8),
              Text(
                '지도 경로선은 실제 API에서 경로 좌표를 받은 참여자만 표시됩니다. '
                '추정 경로는 선으로 표시하지 않습니다.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  final int rank;
  final RecommendedMeetingPoint point;
  final bool selected;
  final VoidCallback onTap;

  const _RecommendationCard({
    required this.rank,
    required this.point,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final fallbackCount =
        point.participantTimes.where((item) => item.isFallback).length;

    return Card(
      color: selected ? colorScheme.primaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    child: Text('$rank'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      point.locationName,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (selected) const Icon(Icons.check_circle),
                ],
              ),
              const SizedBox(height: 6),
              Text(point.address),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  Text('평균 ${point.averageTravelTimeMinutes.toStringAsFixed(1)}분'),
                  Text('최장 ${point.maxTravelTimeMinutes}분'),
                  Text('Cost ${point.cost.toStringAsFixed(2)}'),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                fallbackCount == 0
                    ? '모든 참여자 실제 경로 조회 성공'
                    : '$fallbackCount명은 거리 기반 추정값 사용',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fallbackCount == 0
                      ? colorScheme.primary
                      : colorScheme.error,
                ),
              ),
              const Divider(height: 18),
              ...point.participantTimes.map(
                (item) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${item.userName} · ${item.transportMode}'),
                      ),
                      Text(
                        '${item.travelTimeMinutes}분 / ${item.distanceMeters}m',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (item.isFallback)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(Icons.info_outline, size: 15),
                        ),
                    ],
                  ),
                ),
              ),
              if (point.description != null) ...[
                const SizedBox(height: 6),
                Text(
                  point.description!,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
