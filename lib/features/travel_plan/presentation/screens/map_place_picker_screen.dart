import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/map/models/place_candidate.dart';
import '../../../../core/map/providers/kakao_map_provider.dart';
import '../../../../core/map/widgets/kakao_map_view_widget.dart';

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
  PlaceCandidate? _selectedPlace;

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
    super.dispose();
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

    final displayLat = _selectedPlace?.latitude ?? mapState.cameraCenterLat;
    final displayLng = _selectedPlace?.longitude ?? mapState.cameraCenterLng;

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
            child: KakaoMapViewWidget(
              origin: _selectedPlace,
              centerLat: displayLat,
              centerLng: displayLng,
              zoomScale: _selectedPlace != null ? 1.0 : mapState.cameraZoomScale,
              onMarkerTap: (place) {
                setState(() {
                  _selectedPlace = place;
                });
              },
            ),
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
                            onTap: () {
                              setState(() {
                                _selectedPlace = place;
                              });
                            },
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
