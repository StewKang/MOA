import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../travel_plan/presentation/providers/travel_plan_provider.dart';
import '../../travel_plan/data/models/schedule_item_model.dart';
import '../../travel_plan/data/models/travel_plan_model.dart';

/// 오프라인 지도 및 장소 리스트 화면 (Flutter Map + 슬라이딩 사이드 리스트 + 여행 선택기)
class OfflineMapScreen extends ConsumerStatefulWidget {
  const OfflineMapScreen({super.key});

  @override
  ConsumerState<OfflineMapScreen> createState() => _OfflineMapScreenState();
}

class _OfflineMapScreenState extends ConsumerState<OfflineMapScreen> {
  final MapController _mapController = MapController();
  ScheduleItemModel? _selectedItem;

  // 기본 중심 좌표 (서울 시청)
  static final LatLng _defaultCenter = LatLng(37.5666, 126.9784);

  @override
  void initState() {
    super.initState();
    // 화면 진입 시 만약 활성 계획이 없고 전체 계획이 있다면 첫 번째 계획 자동 로드
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(travelPlanProvider);
      if (state.currentPlan == null && state.allPlans.isNotEmpty) {
        ref.read(travelPlanProvider.notifier).loadPlan(state.allPlans.first.travelId);
      }
    });
  }

  void _zoomIn() {
    final currentZoom = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, currentZoom + 1);
  }

  void _zoomOut() {
    final currentZoom = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, currentZoom - 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final planState = ref.watch(travelPlanProvider);

    // 현재 활성 계획의 세부 일정 중 위경도가 있는 유효 장소들
    final allItems = planState.items;
    final validMarkers = allItems
        .where((item) => item.latitude != null && item.longitude != null)
        .toList();

    // 지도 초기 중심점 결정
    final LatLng initialCenter = validMarkers.isNotEmpty
        ? LatLng(validMarkers.first.latitude!, validMarkers.first.longitude!)
        : _defaultCenter;

    return Scaffold(
      appBar: AppBar(
        title: const Text('오프라인 지도 및 장소 리스트'),
        actions: [
          // 우측 사이드 슬라이드 리스트 열기 버튼
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.list_alt_rounded),
              tooltip: '장소 일정 리스트',
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // 우측 슬라이드 드로어
      endDrawer: Drawer(
        width: 320,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 드로어 상단: 여행 선택 드롭다운 및 요약 정보
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  border: Border(
                    bottom: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.map_rounded, color: colorScheme.primary, size: 24),
                        const SizedBox(width: 8),
                        Text(
                          '여행 장소 아카이브',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 여행 선택 드롭다운
                    if (planState.allPlans.isNotEmpty)
                      DropdownButtonHideUnderline(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colorScheme.outlineVariant),
                          ),
                          child: DropdownButton<String>(
                            value: planState.currentPlan?.travelId,
                            isExpanded: true,
                            hint: const Text('여행을 선택하세요'),
                            items: planState.allPlans.map((plan) {
                              return DropdownMenuItem<String>(
                                value: plan.travelId,
                                child: Text(
                                  plan.title,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (String? travelId) {
                              if (travelId != null) {
                                ref.read(travelPlanProvider.notifier).loadPlan(travelId);
                                setState(() {
                                  _selectedItem = null;
                                });
                              }
                            },
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Chip(
                      label: Text('현재 계획 마커 장소: ${validMarkers.length}개'),
                      backgroundColor: colorScheme.primaryContainer,
                      labelStyle: TextStyle(
                        color: colorScheme.onPrimaryContainer,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              // 2. 드로어 하단: 스크롤 가능한 장소/일정 리스트
              Expanded(
                child: validMarkers.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Text(
                            '선택된 여행에 위경도 좌표가 입력된 일정이 없습니다.\n\n(참고: 테스트를 위해 Firebase 콘솔에서 schedules에 latitude, longitude 필드를 추가해 보세요!)',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: validMarkers.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = validMarkers[index];
                          final isSelected = _selectedItem?.id == item.id;

                          return Card(
                            elevation: isSelected ? 3 : 1,
                            color: isSelected
                                ? colorScheme.primaryContainer.withValues(alpha: 0.4)
                                : null,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: isSelected
                                  ? BorderSide(color: colorScheme.primary, width: 1.5)
                                  : BorderSide.none,
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: colorScheme.primary,
                                child: Icon(
                                  _getCategoryIcon(item.category),
                                  color: colorScheme.onPrimary,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                item.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  '${item.startTimeFormatted} · ${item.displayLocation}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              onTap: () {
                                setState(() {
                                  _selectedItem = item;
                                });
                                _mapController.move(
                                  LatLng(item.latitude!, item.longitude!),
                                  16.0,
                                );
                                Navigator.pop(context);
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      body: Stack(
        children: [
          // 1. 플러터 맵 뷰어
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: 14.0,
              onTap: (_, __) {
                if (_selectedItem != null) {
                  setState(() {
                    _selectedItem = null;
                  });
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.moa.moa',
              ),
              MarkerLayer(
                markers: validMarkers.map((item) {
                  final isSelected = _selectedItem?.id == item.id;
                  return Marker(
                    point: LatLng(item.latitude!, item.longitude!),
                    width: 44,
                    height: 44,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedItem = item;
                        });
                        _mapController.move(
                          LatLng(item.latitude!, item.longitude!),
                          16.0,
                        );
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colorScheme.error
                              : colorScheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 6,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(
                          _getCategoryIcon(item.category),
                          color: colorScheme.onPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),

          // 2. 우측 하단 줌인 / 줌아웃 컨트롤 버튼
          Positioned(
            right: 16,
            bottom: _selectedItem != null ? 180 : 24,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'zoom_in',
                  onPressed: _zoomIn,
                  child: const Icon(Icons.add_rounded),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'zoom_out',
                  onPressed: _zoomOut,
                  child: const Icon(Icons.remove_rounded),
                ),
              ],
            ),
          ),

          // 3. 하단 마커 터치 시 나타나는 상세 토글 카드 (오버레이)
          if (_selectedItem != null)
            Positioned(
              bottom: 24,
              left: 16,
              right: 16,
              child: Card(
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Chip(
                            label: Text(_selectedItem!.categoryLabel),
                            backgroundColor: colorScheme.primaryContainer,
                            labelStyle: TextStyle(
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => setState(() => _selectedItem = null),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _selectedItem!.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '장소: ${_selectedItem!.displayLocation}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (_selectedItem!.memo.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          '메모: ${_selectedItem!.memo}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'transport':
        return Icons.directions_car_rounded;
      case 'meal':
        return Icons.restaurant_rounded;
      case 'activity':
      default:
        return Icons.place_rounded;
    }
  }
}
