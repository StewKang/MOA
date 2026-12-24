import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/map/models/place_candidate.dart';
import '../../../../core/map/services/transit_route_service.dart';
import '../../data/models/schedule_item_model.dart';

/// 이동 수단 문자열 정규화 헬퍼 함수
String normalizeTransportMode(String? mode) {
  if (mode == null || mode.trim().isEmpty) return '지하철';
  const validModes = ['지하철', '버스', '자동차', '도보', '기타'];
  if (validModes.contains(mode)) return mode;
  return '지하철';
}

/// 일정 상세 정보 입력 및 수정 다이얼로그 (이동 카드 전용 출발/목적지 & 목적지 위경도 자동 연동)
class ScheduleDetailDialog extends StatefulWidget {
  final ScheduleItemModel item;
  final ValueChanged<ScheduleItemModel> onSave;
  final ValueChanged<String>? onDelete;

  const ScheduleDetailDialog({
    super.key,
    required this.item,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<ScheduleDetailDialog> createState() => _ScheduleDetailDialogState();
}

class _ScheduleDetailDialogState extends State<ScheduleDetailDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _titleController;
  late TextEditingController _locationController;
  late TextEditingController _memoController;

  // 이동 카테고리 전용 컨트롤러 및 상태
  late TextEditingController _originController;
  late TextEditingController _destinationController;
  late String _selectedTransportMode;

  late String _selectedCategory;
  late int _startSlotIndex;
  late int _endSlotIndex; // 도착 시간 슬롯 (startSlotIndex + durationSlots)

  // 선택된 장소의 위도/경도 저장 변수
  double? _selectedLatitude;
  double? _selectedLongitude;

  // 1분 단위 소요시간/거리 계산 및 사용자 선택 상태
  int? _calculatedDurationMins;
  int? _calculatedDistanceMeters;
  bool _isCalculatingTime = false;
  int? _appliedEstimatedMins;
  int? _appliedEstimatedMeters;

  static const List<String> _transportModes = [
    '지하철',
    '버스',
    '자동차',
    '도보',
    '기타',
  ];

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item.title);
    _locationController = TextEditingController(text: widget.item.location);
    _memoController = TextEditingController(text: widget.item.memo);

    _originController = TextEditingController(text: widget.item.origin);
    _destinationController = TextEditingController(text: widget.item.destination);
    _selectedTransportMode = normalizeTransportMode(widget.item.transportMode);

    _selectedCategory = widget.item.category;
    _startSlotIndex = widget.item.startSlotIndex;
    _endSlotIndex = (_startSlotIndex + widget.item.durationSlots).clamp(1, 48);

    // 기존 저장된 위경도 초기화
    _selectedLatitude = widget.item.latitude;
    _selectedLongitude = widget.item.longitude;

    _appliedEstimatedMins = widget.item.estimatedDurationMinutes;
    _appliedEstimatedMeters = widget.item.estimatedDistanceMeters;

    _originController.addListener(_onRouteInputChanged);
    _destinationController.addListener(_onRouteInputChanged);

    if (_selectedCategory == 'transport') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateEstimatedRoute();
      });
    }
  }

  @override
  void dispose() {
    _originController.removeListener(_onRouteInputChanged);
    _destinationController.removeListener(_onRouteInputChanged);
    _titleController.dispose();
    _locationController.dispose();
    _memoController.dispose();
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  void _onRouteInputChanged() {
    if (_selectedCategory == 'transport') {
      _updateEstimatedRoute();
    }
  }

  Future<void> _updateEstimatedRoute() async {
    final origin = _originController.text.trim();
    final destination = _destinationController.text.trim();

    if (origin.isEmpty || destination.isEmpty) {
      if (mounted) {
        setState(() {
          _calculatedDurationMins = null;
          _calculatedDistanceMeters = null;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isCalculatingTime = true;
      });
    }

    final service = KakaoTransitRouteService();
    final summary = await service.calculateRouteForMode(
      origin: PlaceCandidate(id: 'orig', placeName: origin, latitude: 0.0, longitude: 0.0),
      destination: PlaceCandidate(id: 'dest', placeName: destination, latitude: 0.0, longitude: 0.0),
      transportMode: _selectedTransportMode,
    );

    if (mounted) {
      setState(() {
        _calculatedDurationMins = summary.totalDurationMinutes;
        _calculatedDistanceMeters = summary.totalDistanceMeters;
        _isCalculatingTime = false;
      });
    }
  }

  Future<void> _openMapPlacePickerFor(
    TextEditingController controller, {
    bool isMainLocation = false,
    bool isDestination = false,
  }) async {
    final pickedPlace = await context.push<PlaceCandidate>(
      '/travel-plan/map-picker',
    );
    if (pickedPlace != null && mounted) {
      setState(() {
        controller.text = pickedPlace.placeName;
        // 일반 장소이거나, 이동 카테고리의 '목적지'인 경우 위경도를 메인 마커 좌표로 반영
        if (isMainLocation || isDestination) {
          _selectedLatitude = pickedPlace.latitude;
          _selectedLongitude = pickedPlace.longitude;
        }
      });
      if (_selectedCategory == 'transport') {
        _updateEstimatedRoute();
      }
    }
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final isTransport = _selectedCategory == 'transport';
      final originText = _originController.text.trim();
      final destText = _destinationController.text.trim();
      final normalizedMode = normalizeTransportMode(_selectedTransportMode);

      final calculatedDurationSlots = (_endSlotIndex - _startSlotIndex).clamp(1, 48);

      String computedLocation = _locationController.text.trim();
      if (isTransport) {
        final List<String> locParts = [];
        if (originText.isNotEmpty && destText.isNotEmpty) {
          locParts.add('$originText ➔ $destText');
        } else if (originText.isNotEmpty) {
          locParts.add('출발: $originText');
        } else if (destText.isNotEmpty) {
          locParts.add('도착: $destText');
        }
        if (normalizedMode.isNotEmpty) {
          locParts.add('($normalizedMode)');
        }
        computedLocation = locParts.isNotEmpty ? locParts.join(' ') : computedLocation;
      }

      final updated = widget.item.copyWith(
        title: _titleController.text.trim(),
        category: _selectedCategory,
        location: computedLocation,
        latitude: _selectedLatitude,
        longitude: _selectedLongitude,
        memo: _memoController.text.trim(),
        origin: isTransport ? originText : '',
        destination: isTransport ? destText : '',
        transportMode: isTransport ? normalizedMode : '',
        startSlotIndex: _startSlotIndex,
        durationSlots: calculatedDurationSlots,
        estimatedDurationMinutes: isTransport ? _appliedEstimatedMins : null,
        estimatedDistanceMeters: isTransport ? _appliedEstimatedMeters : null,
      );

      widget.onSave(updated);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isTransport = _selectedCategory == 'transport';

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            _getCategoryIcon(_selectedCategory),
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text(widget.item.title.isEmpty ? '새 일정 추가' : '일정 상세 편집'),
        ],
      ),
      content: SingleChildScrollView(
        child: Container(
          width: double.maxFinite,
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. 카테고리 선택
                Text(
                  '카테고리',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'activity', label: Text('일정')),
                    ButtonSegment(value: 'transport', label: Text('이동')),
                    ButtonSegment(value: 'meal', label: Text('식사')),
                    ButtonSegment(value: 'custom', label: Text('기타')),
                  ],
                  selected: {_selectedCategory},
                  onSelectionChanged: (newSelection) {
                    setState(() {
                      _selectedCategory = newSelection.first;
                      if (_selectedCategory == 'transport') {
                        _updateEstimatedRoute();
                      }
                    });
                  },
                ),
                const SizedBox(height: 16),

                // 2. 제목
                TextFormField(
                  controller: _titleController,
                  decoration: InputDecoration(
                    labelText: isTransport ? '이동 제목 *' : '일정 제목 *',
                    hintText: isTransport ? '예: KTX 부산행 이동, 숙소 이동' : '예: 해운대 해수욕장, 점심 식사',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (val) =>
                      val == null || val.trim().isEmpty ? '제목을 입력해 주세요' : null,
                ),
                const SizedBox(height: 14),

                // 3. '이동' 전용 출발지/목적지/이동수단 폼
                if (isTransport) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _originController,
                          decoration: const InputDecoration(
                            labelText: '출발지',
                            hintText: '예: 서울역, 김포공항',
                            prefixIcon: Icon(Icons.trip_origin_rounded),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        icon: const Icon(Icons.map_rounded),
                        tooltip: '출발지 지도에서 검색',
                        onPressed: () => _openMapPlacePickerFor(_originController),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _destinationController,
                          decoration: const InputDecoration(
                            labelText: '목적지',
                            hintText: '예: 부산역, 호텔',
                            prefixIcon: Icon(Icons.location_on_rounded),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        icon: const Icon(Icons.map_rounded),
                        tooltip: '목적지 지도에서 검색 (도착지 위경도 연동)',
                        onPressed: () => _openMapPlacePickerFor(_destinationController, isDestination: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<String>(
                    value: _selectedTransportMode,
                    decoration: const InputDecoration(
                      labelText: '이동 수단',
                      prefixIcon: Icon(Icons.directions_transit_rounded),
                      border: OutlineInputBorder(),
                    ),
                    items: _transportModes.map((mode) {
                      return DropdownMenuItem(
                        value: mode,
                        child: Text(mode),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          _selectedTransportMode = val;
                        });
                        _updateEstimatedRoute();
                      }
                    },
                  ),
                  const SizedBox(height: 14),

                  if (_calculatedDurationMins != null || _isCalculatingTime)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colorScheme.secondary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: _isCalculatingTime
                          ? const Row(
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(width: 10),
                                Text('예상 소요시간 연산 중...', style: TextStyle(fontSize: 12)),
                              ],
                            )
                          : Row(
                              children: [
                                Icon(Icons.auto_awesome_rounded, color: colorScheme.primary, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '추천 예상 소요시간: $_calculatedDurationMins분',
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: colorScheme.onSecondaryContainer,
                                        ),
                                      ),
                                      if (_calculatedDistanceMeters != null)
                                        Text(
                                          '추정 거리: ${(_calculatedDistanceMeters! / 1000.0).toStringAsFixed(1)} km ($_selectedTransportMode)',
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: colorScheme.onSecondaryContainer.withValues(alpha: 0.85),
                                            fontSize: 11,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.tonal(
                                  onPressed: () {
                                    final mins = _calculatedDurationMins!;
                                    final calculatedSlots = (mins / 30.0).ceil().clamp(1, 48);
                                    setState(() {
                                      _appliedEstimatedMins = mins;
                                      _appliedEstimatedMeters = _calculatedDistanceMeters;
                                      _endSlotIndex = (_startSlotIndex + calculatedSlots).clamp(_startSlotIndex + 1, 48);
                                    });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('예상 이동시간($mins분 ➔ $calculatedSlots슬롯)이 카드에 적용되었습니다.'),
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    textStyle: const TextStyle(fontSize: 12),
                                  ),
                                  child: const Text('이 시간 적용'),
                                ),
                              ],
                            ),
                    ),
                ] else ...[
                  // 일반 카테고리: 장소/위치 (직접 입력 + 지도 검색)
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _locationController,
                          decoration: const InputDecoration(
                            labelText: '장소 / 위치',
                            hintText: '예: 부산 해운대구',
                            prefixIcon: Icon(Icons.location_on_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        icon: const Icon(Icons.map_rounded),
                        tooltip: '장소 지도에서 검색',
                        onPressed: () => _openMapPlacePickerFor(_locationController, isMainLocation: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // 4. 출발 시간 & 도착 시간 편집 폼
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: _startSlotIndex,
                        decoration: InputDecoration(
                          labelText: isTransport ? '출발 시간' : '시작 시간',
                          prefixIcon: const Icon(Icons.access_time_rounded),
                          border: const OutlineInputBorder(),
                        ),
                        items: List.generate(48, (index) {
                          final hour = index ~/ 2;
                          final minute = (index % 2) * 30;
                          final timeStr =
                              '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
                          return DropdownMenuItem(
                            value: index,
                            child: Text(timeStr),
                          );
                        }),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _startSlotIndex = val;
                              if (_endSlotIndex <= _startSlotIndex) {
                                _endSlotIndex = _mathMax(_startSlotIndex + 1, 48);
                              }
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: _endSlotIndex,
                        decoration: InputDecoration(
                          labelText: isTransport ? '도착 시간' : '종료 시간',
                          prefixIcon: const Icon(Icons.flag_rounded),
                          border: const OutlineInputBorder(),
                        ),
                        items: List.generate(48, (index) {
                          final slotIdx = index + 1;
                          final hour = slotIdx ~/ 2;
                          final minute = (slotIdx % 2) * 30;
                          final timeStr =
                              '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
                          return DropdownMenuItem(
                            value: slotIdx,
                            child: Text(timeStr),
                          );
                        }).where((item) => item.value! > _startSlotIndex).toList(),
                        onChanged: (val) {
                          if (val != null && val > _startSlotIndex) {
                            setState(() {
                              _endSlotIndex = val;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 5. 메모
                TextFormField(
                  controller: _memoController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: '메모 / 참고사항',
                    hintText: '예: 승차권 예매 완료, 바우처 지참',
                    prefixIcon: Icon(Icons.notes_rounded),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.onDelete != null)
          IconButton(
            icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
            tooltip: '일정 삭제',
            onPressed: () {
              widget.onDelete!(widget.item.id);
              Navigator.pop(context);
            },
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('저장'),
        ),
      ],
    );
  }

  int _mathMax(int a, int b) => a > b ? a : b;

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'activity':
        return Icons.event_note_rounded;
      case 'transport':
        return Icons.directions_car_rounded;
      case 'meal':
        return Icons.restaurant_rounded;
      case 'custom':
      default:
        return Icons.add_circle_outline_rounded;
    }
  }
}
