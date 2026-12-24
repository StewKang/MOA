import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/map/models/place_candidate.dart';
import '../../../../core/map/providers/kakao_map_provider.dart';

/// 지도 장소 선택 전용 화면 (목적지 / 출발지 선택용)
class MapPlacePickerScreen extends ConsumerStatefulWidget {
  final String? initialQuery;

  const MapPlacePickerScreen({
    super.key,
    this.initialQuery,
  });

  @override
  ConsumerState<MapPlacePickerScreen> createState() =>
      _MapPlacePickerScreenState();
}

class _MapPlacePickerScreenState extends ConsumerState<MapPlacePickerScreen> {
  final TextEditingController _searchController = TextEditingController();
  final MapController _mapController = MapController();
  PlaceCandidate? _selectedPlace;

  /// flutter_map 이 첫 프레임을 그리기 전에는 camera 를 쓸 수 없으므로 준비 여부를 추적한다.
  bool _mapReady = false;
  static const LatLng _defaultCenter = LatLng(37.5665, 126.9780); // 서울시청

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null && widget.initialQuery!.isNotEmpty) {
      _searchController.text = widget.initialQuery!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(kakaoMapProvider.notifier).searchPlaces(widget.initialQuery!);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// 선택한 장소로 카메라를 이동한다 (현재 줌이 너무 멀면 가까이 확대).
  void _focusPlace(PlaceCandidate place) {
    setState(() => _selectedPlace = place);
    if (!_mapReady) return;
    final zoom = _mapController.camera.zoom;
    _mapController.move(
      LatLng(place.latitude, place.longitude),
      zoom < 15 ? 16 : zoom,
    );
  }

  /// 검색 결과 전체가 보이도록 카메라를 맞춘다.
  void _fitResults(List<PlaceCandidate> results) {
    if (!_mapReady || results.isEmpty) return;
    if (results.length == 1) {
      _mapController.move(
          LatLng(results.first.latitude, results.first.longitude), 16);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          for (final r in results) LatLng(r.latitude, r.longitude),
        ],
        padding: const EdgeInsets.all(48),
        maxZoom: 16,
      ),
    );
  }

  Widget _buildMap(ColorScheme colorScheme, List<PlaceCandidate> results) {
    final selected = _selectedPlace;
    return Container(
      height: 280,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: selected != null
              ? LatLng(selected.latitude, selected.longitude)
              : _defaultCenter,
          initialZoom: selected != null ? 16 : 12,
          minZoom: 3,
          maxZoom: 18,
          interactionOptions: const InteractionOptions(
            // 회전은 막고 이동/핀치 확대/더블탭 확대만 허용
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapReady: () {
            _mapReady = true;
            // 화면 진입 시 이미 검색 결과가 있으면 그 범위로 맞춘다.
            if (selected == null) _fitResults(results);
          },
        ),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.moa.moa',
          ),
          MarkerLayer(
            markers: [
              for (final place in results)
                if (place.id != selected?.id) _marker(place, false, colorScheme),
              if (selected != null) _marker(selected, true, colorScheme),
            ],
          ),
          const RichAttributionWidget(
            alignment: AttributionAlignment.bottomLeft,
            attributions: [
              TextSourceAttribution('© OpenStreetMap contributors'),
            ],
          ),
        ],
      ),
    );
  }

  Marker _marker(PlaceCandidate place, bool selected, ColorScheme colorScheme) {
    final size = selected ? 48.0 : 36.0;
    return Marker(
      point: LatLng(place.latitude, place.longitude),
      width: size,
      height: size,
      // 핀 끝이 좌표에 오도록 위쪽 정렬
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: () => _focusPlace(place),
        child: Icon(
          Icons.location_on_rounded,
          size: size,
          color: selected ? colorScheme.primary : colorScheme.error,
          shadows: const [Shadow(color: Colors.black38, blurRadius: 4)],
        ),
      ),
    );
  }

  void _onSearch() {
    ref.read(kakaoMapProvider.notifier).searchPlaces(_searchController.text.trim());
  }

  void _confirmSelection(PlaceCandidate place) {
    Navigator.pop(context, place);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mapState = ref.watch(kakaoMapProvider);

    // 새 검색 결과가 오면 이전 선택을 풀고 결과 범위로 지도를 이동한다.
    ref.listen<List<PlaceCandidate>>(
      kakaoMapProvider.select((s) => s.searchResults),
      (previous, next) {
        if (identical(previous, next) || next.isEmpty) return;
        setState(() => _selectedPlace = null);
        _fitResults(next);
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('지도에서 장소 검색'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: Column(
        children: [
          // 상단 장소 검색바
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onSubmitted: (_) => _onSearch(),
                    decoration: InputDecoration(
                      labelText: '장소 또는 주소 검색',
                      hintText: '예: 해운대 해수욕장, 서울역, 자매국수',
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
          ),

          // 지도 뷰포트
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildMap(colorScheme, mapState.searchResults),
          ),
          const SizedBox(height: 12),

          // 검색 결과 리스트 / 선택된 장소 정보
          Expanded(
            child: mapState.isLoading
                ? const Center(child: CircularProgressIndicator())
                : mapState.searchResults.isEmpty
                    ? Center(
                        child: Text(
                          mapState.query.isNotEmpty
                              ? '검색 결과가 없습니다.'
                              : '원하시는 장소를 검색해 보세요.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: mapState.searchResults.length,
                        separatorBuilder: (context, index) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final place = mapState.searchResults[index];
                          final isSelected = _selectedPlace?.id == place.id;

                          return ListTile(
                            selected: isSelected,
                            selectedTileColor: colorScheme.primaryContainer.withValues(alpha: 0.3),
                            leading: Icon(
                              Icons.location_on_rounded,
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                            title: Text(
                              place.placeName,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isSelected ? colorScheme.primary : null,
                              ),
                            ),
                            subtitle: Text(
                              place.displayAddress,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: () => _confirmSelection(place),
                              child: const Text('선택'),
                            ),
                            onTap: () => _focusPlace(place),
                          );
                        },
                      ),
          ),

          // 하단 선택 확인 바
          if (_selectedPlace != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.shadow.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.check_circle_rounded, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedPlace!.placeName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _selectedPlace!.displayAddress,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _confirmSelection(_selectedPlace!),
                        child: const Text('이 장소로 목적지/위치 선택하기'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
