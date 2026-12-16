import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import 'ev_socket_icon.dart';

class TorqxMapPinItem {
  final String id;
  final double latitude;
  final double longitude;
  final Color color;
  final IconData icon;
  final String? label;
  final String? operationalStatus;

  const TorqxMapPinItem({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.color,
    required this.icon,
    this.label,
    this.operationalStatus,
  });
}

class TorqxSplitPinMap extends StatefulWidget {
  final double userLat;
  final double userLng;
  final List<TorqxMapPinItem> pins;
  final String? selectedId;
  final void Function(TorqxMapPinItem item) onPinTap;
  final MapController? mapController;
  final List<LatLng> routePoints;
  final VoidCallback? onRecenterGps;
  final void Function(LatLng center, double radiusKm)? onRegionChanged;
  final bool initialExpanded;

  const TorqxSplitPinMap({
    super.key,
    required this.userLat,
    required this.userLng,
    required this.pins,
    required this.onPinTap,
    this.selectedId,
    this.mapController,
    this.routePoints = const [],
    this.onRecenterGps,
    this.onRegionChanged,
    this.initialExpanded = true,
  });

  @override
  State<TorqxSplitPinMap> createState() => TorqxSplitPinMapState();
}

class TorqxSplitPinMapState extends State<TorqxSplitPinMap>
    with SingleTickerProviderStateMixin {
  late final MapController _internalController;
  late final AnimationController _pulseController;
  late double _mapHeightFraction;
  bool _isDragging = false;
  Timer? _regionDebounce;
  LatLng? _lastFetchedCenter;

  MapController get _controller => widget.mapController ?? _internalController;
  bool get _isExpanded => _mapHeightFraction > 0.43;

  @override
  void initState() {
    super.initState();
    _mapHeightFraction = widget.initialExpanded ? 0.50 : 0.34;
    _internalController = MapController();
    _lastFetchedCenter = LatLng(widget.userLat, widget.userLng);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  bool _routesEqual(List<LatLng> a, List<LatLng> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    if (a.isEmpty) return true;
    return a.first == b.first && a.last == b.last;
  }

  @override
  void didUpdateWidget(covariant TorqxSplitPinMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.routePoints.length >= 2 &&
        !_routesEqual(oldWidget.routePoints, widget.routePoints)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _controller.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(widget.routePoints),
              padding: const EdgeInsets.all(42),
            ),
          );
        } catch (_) {}
      });
    } else if ((oldWidget.routePoints.isNotEmpty && widget.routePoints.isEmpty) ||
        (oldWidget.selectedId != null &&
            widget.selectedId == null &&
            widget.routePoints.isEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        recenterToUserGps();
      });
    } else if (oldWidget.userLat != widget.userLat ||
        oldWidget.userLng != widget.userLng) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _controller.move(
            LatLng(widget.userLat, widget.userLng),
            _controller.camera.zoom,
          );
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    _regionDebounce?.cancel();
    _pulseController.dispose();
    if (widget.mapController == null) {
      _internalController.dispose();
    }
    super.dispose();
  }

  /// Recenters the map camera onto the user's live GPS location at [zoom].
  void recenterToUserGps({double zoom = 13.5}) {
    _regionDebounce?.cancel();
    _lastFetchedCenter = LatLng(widget.userLat, widget.userLng);
    try {
      _controller.move(LatLng(widget.userLat, widget.userLng), zoom);
    } catch (_) {}
  }

  void _recenterGps() {
    final currentZoom = _controller.camera.zoom;
    final targetZoom = currentZoom < 13.0 ? 13.5 : currentZoom;
    recenterToUserGps(zoom: targetZoom);
    widget.onRecenterGps?.call();
  }

  void _focusPin(TorqxMapPinItem item) {
    final currentZoom = _controller.camera.zoom;
    final targetZoom = currentZoom < 14.0 ? 14.5 : currentZoom;
    _controller.move(LatLng(item.latitude, item.longitude), targetZoom);
    widget.onPinTap(item);
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    final mapHeight = screenH * _mapHeightFraction.clamp(0.22, 0.68);

    // Put selected pin last so it renders on top of overlapping pins
    final orderedPins = [...widget.pins];
    if (widget.selectedId != null) {
      orderedPins.sort((a, b) {
        if (a.id == widget.selectedId) return 1;
        if (b.id == widget.selectedId) return -1;
        return 0;
      });
    }

    return AnimatedContainer(
      duration:
          _isDragging ? Duration.zero : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: mapHeight,
      width: double.infinity,
      color: const Color(0xFFE5E7EB),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: LatLng(widget.userLat, widget.userLng),
              initialZoom: 13.0,
              minZoom: 3,
              maxZoom: 18,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onPositionChanged: (camera, hasGesture) {
                if (!hasGesture || widget.onRegionChanged == null) return;
                _regionDebounce?.cancel();
                _regionDebounce = Timer(const Duration(milliseconds: 900), () {
                  if (!mounted) return;
                  final prev = _lastFetchedCenter;
                  final movedKm = prev == null
                      ? 999.0
                      : const Distance().as(
                          LengthUnit.Kilometer,
                          prev,
                          camera.center,
                        );
                  if (movedKm >= 3.0) {
                    double radiusKm = 25.0;
                    try {
                      final bounds = camera.visibleBounds;
                      final diagKm = const Distance().as(
                        LengthUnit.Kilometer,
                        bounds.northEast,
                        bounds.southWest,
                      );
                      if (diagKm.isFinite && diagKm > 0) {
                        radiusKm = (diagKm / 2).clamp(15.0, 60.0);
                      }
                    } catch (_) {}
                    _lastFetchedCenter = camera.center;
                    widget.onRegionChanged!(camera.center, radiusKm);
                  }
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.torqx.consumer',
                tileBuilder: (context, tileWidget, tile) {
                  return ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      0.33, 0.33, 0.33, 0, 28,
                      0.33, 0.33, 0.33, 0, 30,
                      0.33, 0.33, 0.33, 0, 34,
                      0,    0,    0,    1,  0,
                    ]),
                    child: tileWidget,
                  );
                },
              ),
              if (widget.routePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: widget.routePoints,
                      color: const Color(0xFF1F2937),
                      strokeWidth: 4.5,
                      borderColor: Colors.white,
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: LatLng(widget.userLat, widget.userLng),
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    child: AnimatedBuilder(
                      animation: _pulseController,
                      builder: (_, _) {
                        final t = _pulseController.value;
                        final haloSize = 26 + (t * 14);
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: haloSize,
                              height: haloSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF111827).withValues(
                                  alpha: 0.25 - (t * 0.14),
                                ),
                              ),
                            ),
                            Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF111827),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.25),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  ...orderedPins.map((item) {
                    final isSelected = item.id == widget.selectedId;
                    return Marker(
                      point: LatLng(item.latitude, item.longitude),
                      width: 50,
                      height: 56,
                      alignment: Alignment.bottomCenter,
                      child: GestureDetector(
                        onTap: () => _focusPin(item),
                        child: AnimatedScale(
                          scale: isSelected ? 1.22 : 1.0,
                          duration: const Duration(milliseconds: 180),
                          alignment: Alignment.bottomCenter,
                          child: _TeardropPin(
                            color: item.color,
                            icon: item.icon,
                            selected: isSelected,
                            operationalStatus: item.operationalStatus,
                            pulseAnimation: _pulseController,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: Colors.white,
                  elevation: 3,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _recenterGps,
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(
                        Icons.my_location_rounded,
                        color: Color(0xFF111827),
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Material(
                  color: Colors.white,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    onTap: () => setState(
                      () => _mapHeightFraction = _isExpanded ? 0.34 : 0.52,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isExpanded
                                ? Icons.close_fullscreen_rounded
                                : Icons.open_in_full_rounded,
                            size: 14,
                            color: const Color(0xFF111827),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _isExpanded ? 'Split' : 'Expand',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 6,
            right: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.08),
                  width: 1,
                ),
              ),
              child: const Text(
                '© OpenStreetMap',
                style: TextStyle(
                  fontSize: 7.5,
                  color: Color(0xFF6B7280),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => setState(() => _isDragging = true),
              onVerticalDragUpdate: (details) {
                setState(() {
                  _mapHeightFraction =
                      (_mapHeightFraction + (details.delta.dy / screenH))
                          .clamp(0.22, 0.68);
                });
              },
              onVerticalDragEnd: (_) => setState(() => _isDragging = false),
              onVerticalDragCancel: () => setState(() => _isDragging = false),
              onTap: () => setState(
                () => _mapHeightFraction = _isExpanded ? 0.34 : 0.52,
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                child: Container(
                  width: 64,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: const Color(0xFFCBD5E1),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _isExpanded ? 1.0 : 0.0),
                    duration: const Duration(milliseconds: 180),
                    builder: (_, t, _) => CustomPaint(
                      size: const Size(26, 8),
                      painter: _ChevronHandlePainter(flipProgress: t),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChevronHandlePainter extends CustomPainter {
  final double flipProgress;

  const _ChevronHandlePainter({required this.flipProgress});

  @override
  void paint(Canvas canvas, Size size) {
    final outerY = 2.0 + (4.5 * flipProgress);
    final centerY = 6.5 - (4.5 * flipProgress);
    final paint = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;

    final path = Path()
      ..moveTo(2, outerY)
      ..lineTo(13, centerY)
      ..lineTo(24, outerY);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChevronHandlePainter oldDelegate) {
    return oldDelegate.flipProgress != flipProgress;
  }
}

class _TeardropPin extends StatelessWidget {
  final Color color;
  final IconData icon;
  final bool selected;
  final String? operationalStatus;
  final Animation<double>? pulseAnimation;

  const _TeardropPin({
    required this.color,
    required this.icon,
    required this.selected,
    this.operationalStatus,
    this.pulseAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final status = operationalStatus?.toLowerCase();
    final Color effectiveColor;
    final IconData effectiveIcon;
    if (status == 'faulted') {
      effectiveColor = const Color(0xFFDC2626);
      effectiveIcon = Icons.warning_amber_rounded;
    } else if (status == 'charging') {
      effectiveColor = const Color(0xFFD97706);
      effectiveIcon = Icons.bolt_rounded;
    } else {
      effectiveColor = color;
      effectiveIcon = icon;
    }

    return SizedBox(
      width: 44,
      height: 48,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          if (status == 'charging' && pulseAnimation != null)
            Positioned(
              top: 0,
              child: AnimatedBuilder(
                animation: pulseAnimation!,
                builder: (_, _) {
                  final t = pulseAnimation!.value;
                  final ringSize = 32 + (t * 8);
                  return Container(
                    width: ringSize,
                    height: ringSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFD97706).withValues(
                          alpha: 0.7 - (t * 0.45),
                        ),
                        width: 2.2,
                      ),
                    ),
                  );
                },
              ),
            ),
          Positioned(
            top: 4,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: selected ? 0.34 : 0.22),
                    blurRadius: selected ? 8 : 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 2,
            child: Transform.rotate(
              angle: -math.pi / 4,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: effectiveColor,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(15),
                    topRight: Radius.circular(15),
                    bottomRight: Radius.circular(15),
                    bottomLeft: Radius.circular(3),
                  ),
                  border: Border.all(
                    color: Colors.white,
                    width: selected ? 2.8 : 2.0,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: status == 'charging' ? 6.5 : 7.5,
            child: Container(
              width: status == 'charging' ? 21 : 19,
              height: status == 'charging' ? 21 : 19,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: status == 'charging'
                  ? const EvSocketIcon(
                      size: 19,
                      color: Color(0xFFD97706),
                    )
                  : Icon(
                      effectiveIcon,
                      size: 13,
                      color: effectiveColor,
                    ),
            ),
          ),
          if (status == 'faulted')
            Positioned(
              top: 0,
              right: 2,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                alignment: Alignment.center,
                child: const Text(
                  '!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
