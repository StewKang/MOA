import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/map/models/place_candidate.dart';
import '../../../core/map/providers/kakao_map_provider.dart';
import '../../../core/map/widgets/kakao_map_view_widget.dart';

/// 카카오맵 연동 및 대중교통 경로 계산 테스트 화면
class KakaoMapTestScreen extends ConsumerStatefulWidget {
  const KakaoMapTestScreen({super.key});

  @override
  ConsumerState<KakaoMapTestScreen> createState() => _KakaoMapTestScreenState();
}

class _KakaoMapTestScreenState extends ConsumerState<KakaoMapTestScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearch() {
    ref.read(kakaoMapProvider.notifier).searchPlaces(_searchController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mapState = ref.watch(kakaoMapProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('카카오맵 & 대중교통 테스트'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '선택 초기화',
            onPressed: () {
              _searchController.clear();
              ref.read(kakaoMapProvider.notifier).clearAll();
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. API 키 상태 안내 배너
            _buildKeyStatusBanner(context, mapState),
            const SizedBox(height: 20),

            // 2. 키워드/주소 장소 검색바
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onSubmitted: (_) => _onSearch(),
                    decoration: InputDecoration(
                      labelText: '장소 / 주소 검색',
                      hintText: '예: 서울역, 강남역, 인천공항',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _searchController.clear();
                                ref.read(kakaoMapProvider.notifier).searchPlaces('');
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _onSearch,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  ),
                  child: const Text('검색'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 에러 메시지 표시
            if (mapState.errorMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  mapState.errorMessage!,
                  style: TextStyle(color: colorScheme.onErrorContainer),
                ),
              ),

            // 3. 검색 결과 목록
            if (mapState.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: CircularProgressIndicator(),
                ),
              )
            else if (mapState.searchResults.isNotEmpty) ...[
              Text(
                '검색 결과 (${mapState.searchResults.length}건)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: mapState.searchResults.length > 5 ? 5 : mapState.searchResults.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final place = mapState.searchResults[index];
                  return _buildSearchResultTile(context, place);
                },
              ),
              const SizedBox(height: 20),
            ],

            // 4. 지도 뷰포트 (마커 표시 + 카메라 이동 + 경로 그리기)
            KakaoMapViewWidget(
              origin: mapState.selectedOrigin,
              destination: mapState.selectedDestination,
              candidates: mapState.selectedCandidates,
              pathPoints: mapState.polylinePathPoints,
              centerLat: mapState.cameraCenterLat,
              centerLng: mapState.cameraCenterLng,
              zoomScale: mapState.cameraZoomScale,
            ),
            const SizedBox(height: 20),

            // 5. 선택된 출발지 / 도착지 / 후보 지점 현황
            _buildSelectedLocationsCard(context, mapState),
            const SizedBox(height: 20),

            // 6. 경로 계산 버튼 및 대중교통 경로 요약 결과
            _buildRouteSummarySection(context, mapState),
            const SizedBox(height: 20),

            // 7. 향후 travel_plan 연동용 데이터 구조 미리보기
            _buildDataExportPreview(context, mapState),
          ],
        ),
      ),
    );
  }

  /// 키 상태 안내 배너
  Widget _buildKeyStatusBanner(BuildContext context, KakaoMapState mapState) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.map_rounded, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                '카카오맵 SDK & REST API 설정 상태',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildBadge(context, '네이티브 앱 키', mapState.hasNativeKey),
              const SizedBox(width: 8),
              _buildBadge(context, 'REST API 키', mapState.hasRestKey),
            ],
          ),
          if (!mapState.hasRestKey) ...[
            const SizedBox(height: 10),
            Text(
              '※ REST API 키가 미주입 상태인 경우 좌표 기반 대중교통 거리/시간 폴백(Fallback) 알고리즘이 적용됩니다.\n'
              '키 주입 방법: --dart-define=KAKAO_REST_API_KEY=발급받은키',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBadge(BuildContext context, String label, bool isOk) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isOk ? colorScheme.primary : colorScheme.error,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$label: ${isOk ? "OK" : "미설정"}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  /// 검색 결과 타일
  Widget _buildSearchResultTile(BuildContext context, PlaceCandidate place) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      title: Text(
        place.placeName,
        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        place.displayAddress,
        style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.trip_origin_rounded, size: 20),
            tooltip: '출발지로 지정',
            onPressed: () {
              ref.read(kakaoMapProvider.notifier).selectOrigin(place);
            },
          ),
          IconButton(
            icon: const Icon(Icons.location_on_rounded, size: 20),
            tooltip: '도착지로 지정',
            onPressed: () {
              ref.read(kakaoMapProvider.notifier).selectDestination(place);
            },
          ),
          IconButton(
            icon: const Icon(Icons.add_location_alt_rounded, size: 20),
            tooltip: '후보 지점 추가',
            onPressed: () {
              ref.read(kakaoMapProvider.notifier).addCandidate(place);
            },
          ),
        ],
      ),
    );
  }

  /// 선택된 지점 현황 카드
  Widget _buildSelectedLocationsCard(BuildContext context, KakaoMapState mapState) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '선택된 경로 지점',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),

            // 출발지
            ListTile(
              dense: true,
              leading: Icon(Icons.trip_origin_rounded, color: colorScheme.primary),
              title: const Text('출발지'),
              subtitle: Text(
                mapState.selectedOrigin != null
                    ? '${mapState.selectedOrigin!.placeName} (${mapState.selectedOrigin!.displayAddress})'
                    : '출발지를 선택해 주세요',
                style: TextStyle(
                  color: mapState.selectedOrigin != null
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  fontWeight: mapState.selectedOrigin != null
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
            const Divider(height: 1),

            // 도착지
            ListTile(
              dense: true,
              leading: Icon(Icons.location_on_rounded, color: colorScheme.error),
              title: const Text('도착지'),
              subtitle: Text(
                mapState.selectedDestination != null
                    ? '${mapState.selectedDestination!.placeName} (${mapState.selectedDestination!.displayAddress})'
                    : '도착지를 선택해 주세요',
                style: TextStyle(
                  color: mapState.selectedDestination != null
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  fontWeight: mapState.selectedDestination != null
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),

            // 추가 후보지
            if (mapState.selectedCandidates.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 16),
                child: Text(
                  '후보지 (${mapState.selectedCandidates.length}개)',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...mapState.selectedCandidates.map(
                (c) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.add_location_rounded, size: 18),
                  title: Text(c.placeName),
                  trailing: IconButton(
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () {
                      ref.read(kakaoMapProvider.notifier).removeCandidate(c.id);
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 경로 연산 영역 및 결과 카드
  Widget _buildRouteSummarySection(BuildContext context, KakaoMapState mapState) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final summary = mapState.routeSummary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: (mapState.selectedOrigin != null &&
                    mapState.selectedDestination != null)
                ? () {
                    ref.read(kakaoMapProvider.notifier).calculateRoute();
                  }
                : null,
            icon: const Icon(Icons.directions_transit_rounded),
            label: const Text('대중교통 예상 경로/시간 연산'),
          ),
        ),
        if (summary != null) ...[
          const SizedBox(height: 16),
          Card(
            color: colorScheme.secondaryContainer.withValues(alpha: 0.5),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '경로 산출 결과 (${summary.primaryMode})',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                      if (summary.isFallback)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '좌표 거리 기반 추정',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.primary,
                              fontSize: 10,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildMetric(context, summary.formattedDuration, '예상 소요시간'),
                      _buildMetric(context, summary.formattedDistance, '예상 이동거리'),
                      _buildMetric(context, '${summary.estimatedFare}원', '추정 요금'),
                      _buildMetric(context, '${summary.transferCount}회', '환승'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMetric(BuildContext context, String value, String label) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// 향후 travel_plan / 중간지점 연동용 데이터구조 미리보기
  Widget _buildDataExportPreview(BuildContext context, KakaoMapState mapState) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final exportData = {
      'origin': mapState.selectedOrigin?.toJson(),
      'destination': mapState.selectedDestination?.toJson(),
      'candidatesCount': mapState.selectedCandidates.length,
      'routeSummary': mapState.routeSummary?.toJson(),
      'targetScheduleCategory': 'transport',
      'formattedTravelPlanLocation': mapState.routeSummary != null
          ? '${mapState.selectedOrigin!.placeName} ➔ ${mapState.selectedDestination!.placeName} (${mapState.routeSummary!.primaryMode})'
          : null,
    };

    final jsonStr = const JsonEncoder.withIndent('  ').convert(exportData);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'travel_plan / 중간지점 연동용 페이로드 구조',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  jsonStr,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
