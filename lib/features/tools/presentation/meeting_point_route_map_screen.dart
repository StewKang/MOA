import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/algorithm/meeting_point/meeting_point_model.dart';
import '../../../core/algorithm/meeting_point/meeting_point_provider.dart';
import '../../../core/map/models/nearby_place.dart';
import 'meeting_add_to_schedule_sheet.dart';

/// 중간 집결지 결과 전용 지도 화면.
/// 핀치/더블탭 확대·축소, 드래그 이동, +/- 버튼, 전체 보기, 참여자별 경로 강조를 지원한다.
class MeetingPointRouteMapScreen extends ConsumerStatefulWidget {
  const MeetingPointRouteMapScreen({super.key});

  @override
  ConsumerState<MeetingPointRouteMapScreen> createState() =>
      _MeetingPointRouteMapScreenState();
}

class _MeetingPointRouteMapScreenState
    extends ConsumerState<MeetingPointRouteMapScreen> {
  static const _palette = <Color>[
    Color(0xFF1E88E5),
    Color(0xFFE53935),
    Color(0xFF43A047),
    Color(0xFF8E24AA),
    Color(0xFFFB8C00),
    Color(0xFF00897B),
    Color(0xFF6D4C41),
    Color(0xFFD81B60),
  ];

  final MapController _mapController = MapController();
  String? _focusedUserId;
  bool _designating = false;

  Color _categoryColor(String label) {
    switch (label) {
      case '음식점':
        return const Color(0xFFEF6C00);
      case '카페':
        return const Color(0xFF6D4C41);
      default:
        return const Color(0xFF2E7D32);
    }
  }

  IconData _categoryIcon(String label) {
    switch (label) {
      case '음식점':
        return Icons.restaurant_rounded;
      case '카페':
        return Icons.local_cafe_rounded;
      default:
        return Icons.photo_camera_rounded;
    }
  }

  /// 시간 선택 -> 기존 일정 등록 또는 새 일정 생성 -> 해당 일정 편집 화면으로 이동
  Future<void> _addToSchedule(RecommendedMeetingPoint point) async {
    final travelId = await showAddMeetingPointToSchedule(context, point);
    if (travelId == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('집결지를 일정에 추가했습니다.')),
    );
    // 스택을 홈으로 리셋한 뒤 편집 화면을 열어, 뒤로가기/종료 시 직전 집결지 화면이 아니라 홈으로 가게 한다.
    context.go('/home');
    context.push('/travel-plan/edit?travelId=$travelId');
  }

  /// 추천 장소를 집결지로 지정: 확인 후 참여자 경로를 새로 계산하고 지도를 갱신한다.
  Future<void> _designate(NearbyPlace nearby) async {
    if (_designating) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('이 장소를 집결지로 지정할까요?'),
        content: Text(
          '${nearby.place.placeName}\n${nearby.place.displayAddress}\n\n'
          '참여자들의 경로와 이동시간을 이 장소 기준으로 다시 계산합니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('집결지로 지정'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _designating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(meetingPointProvider.notifier).designatePoint(nearby.place);
      if (!mounted) return;
      setState(() => _focusedUserId = null);
      final next = ref.read(meetingPointProvider);
      if (next.selectedPoint != null) {
        _fit(_allPoints(next.departures, next.selectedPoint!));
      }
      messenger.showSnackBar(SnackBar(
        content: Text('${nearby.place.placeName}을(를) 집결지로 지정했습니다.'),
      ));
    } catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text('집결지 지정 실패: ${error.toString().replaceFirst('Exception: ', '')}'),
        backgroundColor: Theme.of(context).colorScheme.error,
      ));
    } finally {
      if (mounted) setState(() => _designating = false);
    }
  }

  Color _colorOf(int index) => _palette[index % _palette.length];

  LatLng _ll(MeetingPointCoordinate c) => LatLng(c.latitude, c.longitude);

  /// 참여자 한 명의 표시용 경로: 실제 경로 좌표가 있으면 그대로, 없으면 직선(점선, 추정)
  List<LatLng> _routeOf(
    ParticipantTravelTime time,
    DeparturePoint? departure,
    RecommendedMeetingPoint dest,
  ) {
    if (time.routePoints.length >= 2) {
      return time.routePoints.map(_ll).toList();
    }
    if (departure == null) return const [];
    return [
      LatLng(departure.latitude, departure.longitude),
      LatLng(dest.latitude, dest.longitude),
    ];
  }

  List<LatLng> _allPoints(
    List<DeparturePoint> departures,
    RecommendedMeetingPoint dest,
  ) {
    return [
      LatLng(dest.latitude, dest.longitude),
      for (final d in departures) LatLng(d.latitude, d.longitude),
      for (final t in dest.participantTimes)
        for (final p in t.routePoints) _ll(p),
    ];
  }

  void _fit(List<LatLng> points) {
    if (points.isEmpty) return;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(48, 110, 48, 260),
        maxZoom: 16,
      ),
    );
  }

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    _mapController.move(
      camera.center,
      (camera.zoom + delta).clamp(3.0, 18.0),
    );
  }

  String _distance(int meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)}km'
      : '${meters}m';

  IconData _modeIcon(String mode) {
    switch (mode) {
      case '자동차':
        return Icons.directions_car_rounded;
      case '도보':
        return Icons.directions_walk_rounded;
      case '자전거':
        return Icons.directions_bike_rounded;
      case '버스':
        return Icons.directions_bus_rounded;
      case '지하철':
        return Icons.subway_rounded;
      default:
        return Icons.directions_transit_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(meetingPointProvider);
    final dest = state.selectedPoint;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (dest == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('집결 경로 지도')),
        body: const Center(child: Text('표시할 추천 결과가 없습니다. 먼저 집결지를 계산해 주세요.')),
      );
    }

    final departures = state.departures;
    final byId = {for (final d in departures) d.userId: d};
    final times = dest.participantTimes;
    final destLatLng = LatLng(dest.latitude, dest.longitude);

    // 폴리라인: 포커스된 참여자가 있으면 나머지는 흐리게
    final polylines = <Polyline>[];
    for (var i = 0; i < times.length; i++) {
      final t = times[i];
      final pts = _routeOf(t, byId[t.userId], dest);
      if (pts.length < 2) continue;
      final dim = _focusedUserId != null && _focusedUserId != t.userId;
      final estimated = t.routePoints.length < 2;
      polylines.add(Polyline(
        points: pts,
        strokeWidth: dim ? 3 : 5.5,
        color: _colorOf(i).withValues(alpha: dim ? 0.25 : 0.9),
        borderStrokeWidth: dim ? 0 : 1.5,
        borderColor: Colors.white,
        pattern: estimated
            ? const StrokePattern.dotted()
            : const StrokePattern.solid(),
      ));
    }

    // 선택한 집결지 주변 추천 장소 (로딩/실패 시 빈 목록)
    final nearbyAsync = ref.watch(
        nearbyPlacesProvider((dest.latitude, dest.longitude)));
    final nearby = nearbyAsync.asData?.value ?? const <NearbyPlace>[];

    final markers = <Marker>[
      for (var i = 0; i < nearby.length; i++)
        Marker(
          point: LatLng(nearby[i].place.latitude, nearby[i].place.longitude),
          width: 30,
          height: 30,
          child: GestureDetector(
            onTap: () => _designate(nearby[i]),
            child: Container(
              decoration: BoxDecoration(
                color: _categoryColor(nearby[i].categoryLabel),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 3),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      for (var i = 0; i < times.length; i++)
        if (byId[times[i].userId] != null)
          Marker(
            point: LatLng(byId[times[i].userId]!.latitude,
                byId[times[i].userId]!.longitude),
            width: 96,
            height: 64,
            alignment: Alignment.topCenter,
            child: _PersonMarker(
              name: times[i].userName,
              color: _colorOf(i),
              dim: _focusedUserId != null && _focusedUserId != times[i].userId,
            ),
          ),
      Marker(
        point: destLatLng,
        width: 140,
        height: 76,
        alignment: Alignment.topCenter,
        child: _DestinationMarker(name: dest.locationName),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('집결 경로 지도'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: _allPoints(departures, dest),
                padding: const EdgeInsets.fromLTRB(48, 110, 48, 260),
                maxZoom: 16,
              ),
              minZoom: 3,
              maxZoom: 18,
              interactionOptions: const InteractionOptions(
                // 회전은 막고 이동/핀치 확대/더블탭 확대만 허용
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (_, __) {
                if (_focusedUserId != null) {
                  setState(() => _focusedUserId = null);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.moa.moa',
              ),
              PolylineLayer(polylines: polylines),
              MarkerLayer(markers: markers),
              const RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ],
              ),
            ],
          ),

          // 상단: 추천 후보 전환 칩
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: state.recommendations.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final point = state.recommendations[index];
                  final selected = identical(point, dest);
                  return ChoiceChip(
                    selected: selected,
                    elevation: 2,
                    label: Text(
                        point.isCustom
                            ? '지정 · ${point.locationName}'
                            : '${index + 1}. ${point.locationName}',
                        overflow: TextOverflow.ellipsis),
                    onSelected: (_) {
                      ref.read(meetingPointProvider.notifier).selectPoint(point);
                      setState(() => _focusedUserId = null);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        final next = ref.read(meetingPointProvider);
                        if (next.selectedPoint != null) {
                          _fit(_allPoints(next.departures, next.selectedPoint!));
                        }
                      });
                    },
                  );
                },
              ),
            ),
          ),

          // 우측: 확대/축소/전체 보기
          Positioned(
            right: 12,
            top: 64,
            child: Column(
              children: [
                _MapButton(
                    icon: Icons.add, tooltip: '확대', onTap: () => _zoomBy(1)),
                const SizedBox(height: 8),
                _MapButton(
                    icon: Icons.remove, tooltip: '축소', onTap: () => _zoomBy(-1)),
                const SizedBox(height: 8),
                _MapButton(
                  icon: Icons.fit_screen_rounded,
                  tooltip: '전체 경로 보기',
                  onTap: () {
                    setState(() => _focusedUserId = null);
                    _fit(_allPoints(departures, dest));
                  },
                ),
              ],
            ),
          ),

          // 하단: 참여자별 경로 시트
          DraggableScrollableSheet(
            // 지도를 너무 가리지 않도록 최대 높이를 42%로 제한
            initialChildSize: 0.3,
            minChildSize: 0.12,
            maxChildSize: 0.42,
            snap: true,
            snapSizes: const [0.12, 0.3, 0.42],
            builder: (context, scrollController) {
              return Material(
                color: colorScheme.surface,
                elevation: 10,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(dest.locationName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _designating ? null : () => _addToSchedule(dest),
                          icon: const Icon(Icons.event_available_rounded, size: 18),
                          label: const Text('이 장소를 일정에 추가'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '평균 ${dest.averageTravelTimeMinutes.toStringAsFixed(1)}분 · 최장 ${dest.maxTravelTimeMinutes}분',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),

                    // 주변 추천 장소 카드 (탭하면 집결지로 지정)
                    Row(
                      children: [
                        Text('주변 추천 장소',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(width: 6),
                        Text('탭하면 집결지로 지정',
                            style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant)),
                        const Spacer(),
                        if (_designating)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 128,
                      child: nearbyAsync.when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (_, __) => Center(
                          child: Text('주변 장소를 불러오지 못했습니다.',
                              style: TextStyle(color: colorScheme.error)),
                        ),
                        data: (list) => list.isEmpty
                            ? const Center(child: Text('주변 추천 장소가 없습니다.'))
                            : ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: list.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 10),
                                itemBuilder: (context, i) => _NearbyCard(
                                  index: i + 1,
                                  nearby: list[i],
                                  color: _categoryColor(list[i].categoryLabel),
                                  icon: _categoryIcon(list[i].categoryLabel),
                                  enabled: !_designating,
                                  onTap: () => _designate(list[i]),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('참여자별 경로',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    for (var i = 0; i < times.length; i++)
                      _ParticipantTile(
                        color: _colorOf(i),
                        time: times[i],
                        icon: _modeIcon(times[i].transportMode),
                        distanceLabel: _distance(times[i].distanceMeters),
                        focused: _focusedUserId == times[i].userId,
                        onTap: () {
                          final t = times[i];
                          final already = _focusedUserId == t.userId;
                          setState(
                              () => _focusedUserId = already ? null : t.userId);
                          _fit(already
                              ? _allPoints(departures, dest)
                              : [
                                  destLatLng,
                                  ..._routeOf(t, byId[t.userId], dest),
                                ]);
                        },
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 0,
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                  color: colorScheme.onSurfaceVariant,
                                  width: 2,
                                  style: BorderStyle.solid),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text('실제 경로',
                            style: theme.textTheme.labelSmall),
                        const SizedBox(width: 14),
                        Text('· · · ',
                            style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w900)),
                        Text('추정(직선) 경로',
                            style: theme.textTheme.labelSmall),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NearbyCard extends StatelessWidget {
  final int index;
  final NearbyPlace nearby;
  final Color color;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _NearbyCard({
    required this.index,
    required this.nearby,
    required this.color,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SizedBox(
      width: 168,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        elevation: 1,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: color,
                      child: Text('$index',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 6),
                    Icon(icon, size: 15, color: color),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        nearby.categoryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: color, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  nearby.place.placeName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Text(
                  [
                    if (nearby.detailCategory.isNotEmpty) nearby.detailCategory,
                    '집결지에서 ${nearby.distanceLabel}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _MapButton(
      {required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(width: 44, height: 44, child: Icon(icon)),
        ),
      ),
    );
  }
}

class _PersonMarker extends StatelessWidget {
  final String name;
  final Color color;
  final bool dim;

  const _PersonMarker(
      {required this.name, required this.color, required this.dim});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dim ? 0.4 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold),
            ),
          ),
          Icon(Icons.person_pin_circle_rounded, color: color, size: 32),
        ],
      ),
    );
  }
}

class _DestinationMarker extends StatelessWidget {
  final String name;

  const _DestinationMarker({required this.name});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4),
            ],
          ),
          child: Text(
            '집결지 · $name',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
          ),
        ),
        Icon(Icons.flag_circle_rounded, color: color, size: 40),
      ],
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  final Color color;
  final ParticipantTravelTime time;
  final IconData icon;
  final String distanceLabel;
  final bool focused;
  final VoidCallback onTap;

  const _ParticipantTile({
    required this.color,
    required this.time,
    required this.icon,
    required this.distanceLabel,
    required this.focused,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final transfer = time.transferCount > 0 ? ' · 환승 ${time.transferCount}회' : '';

    return Card(
      elevation: 0,
      color: focused
          ? color.withValues(alpha: 0.12)
          : colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: focused ? color : Colors.transparent, width: 1.5),
      ),
      child: ListTile(
        onTap: onTap,
        dense: true,
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: color,
          child: Text(time.userName.characters.first,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(time.userName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 6),
            Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
            if (time.isFallback) ...[
              const SizedBox(width: 6),
              Text('추정',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: colorScheme.error)),
            ],
          ],
        ),
        subtitle: Text('${time.travelTimeMinutes}분 · $distanceLabel$transfer'),
        trailing: Icon(
          focused ? Icons.visibility_rounded : Icons.my_location_rounded,
          size: 18,
          color: focused ? color : colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
