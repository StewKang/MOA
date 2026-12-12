import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/place_candidate.dart';
import '../services/kakao_search_service.dart';

/// 카카오 지도 뷰포트 위젯 (실시간 지도 타일 이미지 + 마커 표시, 카메라 이동, 경로 폴리라인 지원)
class KakaoMapViewWidget extends StatefulWidget {
  final PlaceCandidate? origin;
  final PlaceCandidate? destination;
  final List<PlaceCandidate> candidates;
  final List<PlaceCandidate> pathPoints;
  /// 여러 참여자의 개별 경로를 동시에 표시한다.
  final List<List<PlaceCandidate>> routeLines;
  final double centerLat;
  final double centerLng;
  final double zoomScale;
  final ValueChanged<PlaceCandidate>? onMarkerTap;

  const KakaoMapViewWidget({
    super.key,
    this.origin,
    this.destination,
    this.candidates = const [],
    this.pathPoints = const [],
    this.routeLines = const [],
    required this.centerLat,
    required this.centerLng,
    this.zoomScale = 1.0,
    this.onMarkerTap,
  });

  @override
  State<KakaoMapViewWidget> createState() => _KakaoMapViewWidgetState();
}

class _KakaoMapViewWidgetState extends State<KakaoMapViewWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _cameraAnimationController;

  @override
  void initState() {
    super.initState();
    _cameraAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant KakaoMapViewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.centerLat != widget.centerLat ||
        oldWidget.centerLng != widget.centerLng ||
        oldWidget.zoomScale != widget.zoomScale) {
      _cameraAnimationController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _cameraAnimationController.dispose();
    super.dispose();
  }

  /// 카카오 Static Map 타일 이미지 URL 생성
  String _buildKakaoStaticMapUrl() {
    final level = (5 - (widget.zoomScale * 2)).clamp(1, 10).round();
    return 'https://dapi.kakao.com/v2/maps/staticmap?center=${widget.centerLng},${widget.centerLat}&lv=$level&size=800x500';
  }

  /// 위도/경도 및 줌 레벨 기반 OSM/Slippy 타일 X,Y 좌표 산출
  static math.Point<int> _latLngToTileXY(double lat, double lng, int zoom) {
    final n = math.pow(2, zoom);
    final x = ((lng + 180.0) / 360.0 * n).floor();
    final latRad = lat * math.pi / 180.0;
    final y = ((1.0 - (math.log(math.tan(latRad) + (1.0 / math.cos(latRad))) / math.pi)) / 2.0 * n).floor();
    return math.Point<int>(x, y);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      height: 280,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
      child: AnimatedBuilder(
        animation: _cameraAnimationController,
        builder: (context, child) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);

              return Stack(
                children: [
                  // 1. 실시간 지도 타일 배경 (카카오 Static Map ➔ 오픈 지도 타일 폴백)
                  Positioned.fill(
                    child: _buildMapBackground(colorScheme),
                  ),

                  // 2. 기존 단일 경로 및 집결지 화면의 다중 경로 표시
                  if (widget.pathPoints.length >= 2)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _RoutePolylinePainter(
                          points: widget.pathPoints,
                          centerLat: widget.centerLat,
                          centerLng: widget.centerLng,
                          zoomScale: widget.zoomScale,
                          canvasSize: size,
                          lineColor: colorScheme.primary,
                        ),
                      ),
                    ),
                  ...widget.routeLines.asMap().entries
                      .where((entry) => entry.value.length >= 2)
                      .map((entry) => Positioned.fill(
                            child: CustomPaint(
                              painter: _RoutePolylinePainter(
                                points: entry.value,
                                centerLat: widget.centerLat,
                                centerLng: widget.centerLng,
                                zoomScale: widget.zoomScale,
                                canvasSize: size,
                                lineColor: <Color>[
                                  colorScheme.primary,
                                  colorScheme.tertiary,
                                  colorScheme.error,
                                  colorScheme.secondary,
                                  Colors.deepPurple,
                                  Colors.teal,
                                ][entry.key % 6],
                              ),
                            ),
                          )),

                  // 3. 마커 표시 (Origin, Destination, Candidates)
                  ..._buildMarkers(context, size),

                  // 4. 지도 카메라 상태 및 좌표 인디케이터
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.my_location_rounded, size: 12, color: colorScheme.primary),
                          const SizedBox(width: 4),
                          Text(
                            '중심: ${widget.centerLat.toStringAsFixed(4)}, ${widget.centerLng.toStringAsFixed(4)}',
                            style: theme.textTheme.labelSmall?.copyWith(fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// 지도 타일 배경 렌더링 (카카오 Static Map ➔ 오픈 타일 맵 이중 폴백)
  Widget _buildMapBackground(ColorScheme colorScheme) {
    if (KakaoSearchService.restApiKey.isNotEmpty) {
      return Image.network(
        _buildKakaoStaticMapUrl(),
        headers: const {
          'Authorization': 'KakaoAK ${KakaoSearchService.restApiKey}',
          'User-Agent': 'MOA/1.0',
        },
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          // 카카오 API 권한 제한 시 글로벌 오픈 지도 타일 레이어로 자동 폴백
          return _buildOpenStreetMapTileLayer(colorScheme);
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return _buildLoadingTile(colorScheme);
        },
      );
    }

    return _buildOpenStreetMapTileLayer(colorScheme);
  }

  /// 오픈 지도(OSM) 타일 그리드 렌더링 (보장된 지도 이미지 표출)
  Widget _buildOpenStreetMapTileLayer(ColorScheme colorScheme) {
    final zoom = 13;
    final tileCenter = _latLngToTileXY(widget.centerLat, widget.centerLng, zoom);

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            // 3x3 타일 그리드 배치
            for (int dx = -1; dx <= 1; dx++)
              for (int dy = -1; dy <= 1; dy++)
                Positioned(
                  left: (constraints.maxWidth / 2) + (dx * 256.0) - 128.0,
                  top: (constraints.maxHeight / 2) + (dy * 256.0) - 128.0,
                  width: 256,
                  height: 256,
                  child: Image.network(
                    'https://tile.openstreetmap.org/$zoom/${tileCenter.x + dx}/${tileCenter.y + dy}.png',
                    headers: const {'User-Agent': 'MOA/1.0'},
                    fit: BoxFit.cover,
                    errorBuilder: (context, err, stack) {
                      return CustomPaint(
                        painter: _GridBackgroundPainter(
                          gridColor: colorScheme.outlineVariant.withValues(alpha: 0.2),
                        ),
                      );
                    },
                  ),
                ),
          ],
        );
      },
    );
  }

  Widget _buildLoadingTile(ColorScheme colorScheme) {
    return Stack(
      children: [
        CustomPaint(
          painter: _GridBackgroundPainter(
            gridColor: colorScheme.outlineVariant.withValues(alpha: 0.2),
          ),
        ),
        const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ],
    );
  }

  /// 마커 레이어 생성
  List<Widget> _buildMarkers(BuildContext context, Size canvasSize) {
    final List<Widget> widgets = [];

    // 출발지 마커 (🟢)
    if (widget.origin != null) {
      widgets.add(_buildMarkerWidget(
        context: context,
        place: widget.origin!,
        label: '출발',
        color: Theme.of(context).colorScheme.primary,
        icon: Icons.trip_origin_rounded,
        canvasSize: canvasSize,
      ));
    }

    // 후보지 마커 (🟡)
    for (int i = 0; i < widget.candidates.length; i++) {
      widgets.add(_buildMarkerWidget(
        context: context,
        place: widget.candidates[i],
        label: '후보 ${i + 1}',
        color: Theme.of(context).colorScheme.tertiary,
        icon: Icons.add_location_alt_rounded,
        canvasSize: canvasSize,
      ));
    }

    // 도착지 마커 (🔴)
    if (widget.destination != null) {
      widgets.add(_buildMarkerWidget(
        context: context,
        place: widget.destination!,
        label: '도착',
        color: Theme.of(context).colorScheme.error,
        icon: Icons.location_on_rounded,
        canvasSize: canvasSize,
      ));
    }

    return widgets;
  }

  /// 좌표를 오프셋 픽셀 위치로 변환하여 마커 렌더링
  Widget _buildMarkerWidget({
    required BuildContext context,
    required PlaceCandidate place,
    required String label,
    required Color color,
    required IconData icon,
    required Size canvasSize,
  }) {
    final offset = _latLngToCanvasOffset(
      lat: place.latitude,
      lng: place.longitude,
      centerLat: widget.centerLat,
      centerLng: widget.centerLng,
      zoomScale: widget.zoomScale,
      canvasSize: canvasSize,
    );

    return Positioned(
      left: offset.dx - 40,
      top: offset.dy - 38,
      child: GestureDetector(
        onTap: () => widget.onMarkerTap?.call(place),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                ],
              ),
              child: Text(
                '$label: ${place.placeName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Icon(icon, color: color, size: 28),
          ],
        ),
      ),
    );
  }

  /// 좌표 -> 캔버스 오프셋 변환
  static Offset _latLngToCanvasOffset({
    required double lat,
    required double lng,
    required double centerLat,
    required double centerLng,
    required double zoomScale,
    required Size canvasSize,
  }) {
    final double cx = canvasSize.width / 2;
    final double cy = canvasSize.height / 2;

    const double latSensitivity = 12000.0;
    const double lngSensitivity = 10000.0;

    final double dx = cx + (lng - centerLng) * lngSensitivity * zoomScale;
    final double dy = cy - (lat - centerLat) * latSensitivity * zoomScale;

    return Offset(dx, dy);
  }
}

/// 배경 타일 그리드 페인터 (네트워크 지연/폴백용)
class _GridBackgroundPainter extends CustomPainter {
  final Color gridColor;

  _GridBackgroundPainter({required this.gridColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    const step = 40.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridBackgroundPainter oldDelegate) => false;
}

/// 경로 선(Polyline) 커스텀 페인터
class _RoutePolylinePainter extends CustomPainter {
  final List<PlaceCandidate> points;
  final double centerLat;
  final double centerLng;
  final double zoomScale;
  final Size canvasSize;
  final Color lineColor;

  _RoutePolylinePainter({
    required this.points,
    required this.centerLat,
    required this.centerLng,
    required this.zoomScale,
    required this.canvasSize,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final offset = _KakaoMapViewWidgetState._latLngToCanvasOffset(
        lat: points[i].latitude,
        lng: points[i].longitude,
        centerLat: centerLat,
        centerLng: centerLng,
        zoomScale: zoomScale,
        canvasSize: canvasSize,
      );

      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RoutePolylinePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.centerLat != centerLat ||
        oldDelegate.centerLng != centerLng ||
        oldDelegate.zoomScale != zoomScale;
  }
}
