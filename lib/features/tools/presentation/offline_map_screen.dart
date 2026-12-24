import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../travel_plan/presentation/providers/travel_plan_provider.dart';
import '../../travel_plan/data/models/schedule_item_model.dart';
import '../../travel_plan/data/models/travel_plan_model.dart';

/// 오프라인 지도 및 장소 리스트 화면 (Flutter Map + 슬라이딩 사이드 리스트 + 장소 메모 수정 기능)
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

  /// 선택된 장소의 제목 및 메모 수정 다이얼로그 오픈
  void _showEditMemoDialog(ScheduleItemModel item) {
    final titleController = TextEditingController(text: item.title);
    final memoController = TextEditingController(text: item.memo);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('장소 정보 및 메모 수정'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: '일정/장소 제목',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: memoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '메모 내용',
                  border: OutlineInputBorder(),
                  hintText: '이 장소와 관련된 메모를 입력하세요.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final updatedItem = item.copyWith(
                title: titleController.text.trim().isNotEmpty
                    ? titleController.text.trim()
                    : item.title,
                memo: memoController.text.trim(),
              );

              ref.read(travelPlanProvider.notifier).addOrUpdateItem(updatedItem);

              setState(() {
                _selectedItem = updatedItem;
              });

              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('장소 정보가 수정되었습니다.'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final planState = ref.watch(travelPlanProvider);

    final allItems = planState.items;
    final validMarkers = allItems
        .where((item) => item.latitude != null && item.longitude != null)
        .toList();

    final LatLng initialCenter = validMarkers.isNotEmpty
        ? LatLng(validMarkers.first.latitude!, validMarkers.first.longitude!)
        : _defaultCenter;

    return Scaffold(
      appBar: AppBar(
        title: const Text('오프라인 지도 및 장소 리스트'),
        actions: [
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
      endDrawer: Drawer(
        width: 320,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                                backgroundColor: _getMarkerColor(item.category),
                                child: Icon(
                                  _getCategoryIcon(item.category),
                                  color: Colors.white,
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
                  final markerColor = _getMarkerColor(item.category);

                  return Marker(
                    point: LatLng(item.latitude!, item.longitude!),
                    width: 48,
                    height: 48,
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
                          color: isSelected ? Colors.amber : markerColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black45,
                              blurRadius: 8,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          _getCategoryIcon(item.category),
                          color: Colors.white,
                          size: 24,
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
            bottom: _selectedItem != null ? 220 : 24,
            child: Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  IconButton(
                    icon: const Icon(Icons.add_rounded),
                    color: colorScheme.primary,
                    tooltip: '확대',
                    onPressed: _zoomIn,
                  ),
                  Divider(height: 1, color: colorScheme.outlineVariant),
                  IconButton(
                    icon: const Icon(Icons.remove_rounded),
                    color: colorScheme.primary,
                    tooltip: '축소',
                    onPressed: _zoomOut,
                  ),
                ],
              ),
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
                          Row(
                            children: [
                              Icon(
                                _getCategoryIcon(_selectedItem!.category),
                                size: 20,
                                color: _getMarkerColor(_selectedItem!.category),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _selectedItem!.categoryLabel,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                tooltip: '장소 및 메모 수정',
                                onPressed: () => _showEditMemoDialog(_selectedItem!),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded, size: 20),
                                onPressed: () => setState(() => _selectedItem = null),
                              ),
                            ],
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
                      if (_selectedItem!.displayLocation.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '장소: ${_selectedItem!.displayLocation}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ],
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

  /// 지도 타일(공원 녹색, 건물 회색, 도로 주황) 위에서 눈에 확 띄는 고채도 컬러 추천
  Color _getMarkerColor(String category) {
    switch (category) {
      case 'transport':
        return const Color(0xFF2563EB); // 일렉트릭 블루 (Royal Blue)
      case 'meal':
        return const Color(0xFFEA580C); // 선셋 오렌지 (Vivid Orange)
      case 'activity':
      default:
        return const Color(0xFFE11D48); // 크림슨 레드 (강렬한 레드 - 지도 위 시인성 1위)
    }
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
