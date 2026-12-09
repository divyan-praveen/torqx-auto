import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class TorqxMapPinItem {
  final String id;
  final double latitude;
  final double longitude;
  final Color color;
  final IconData icon;
  final String? label;

  const TorqxMapPinItem({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.color,
    required this.icon,
    this.label,
  });
}

class TorqxSplitPinMap extends StatefulWidget {
  final double userLat;
  final double userLng;
  final List<TorqxMapPinItem> pins;
  final String? selectedId;
  final void Function(TorqxMapPinItem item) onPinTap;
  final MapController? mapController;

  const TorqxSplitPinMap({
    super.key,
    required this.userLat,
    required this.userLng,
    required this.pins,
    required this.onPinTap,
    this.selectedId,
    this.mapController,
  });

  @override
  State<TorqxSplitPinMap> createState() => _TorqxSplitPinMapState();
}

class _TorqxSplitPinMapState extends State<TorqxSplitPinMap>
    with SingleTickerProviderStateMixin {
  late final MapController _internalController;
  late final AnimationController _pulseController;
  bool _expanded = false;

  MapController get _controller => widget.mapController ?? _internalController;

  @override
  void initState() {
    super.initState();
    _internalController = MapController();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant TorqxSplitPinMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userLat != widget.userLat ||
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
    _pulseController.dispose();
    if (widget.mapController == null) {
      _internalController.dispose();
    }
    super.dispose();
  }

  void _recenterGps() {
    final currentZoom = _controller.camera.zoom;
    final targetZoom = currentZoom < 13.0 ? 13.5 : currentZoom;
    _controller.move(LatLng(widget.userLat, widget.userLng), targetZoom);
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
    final splitHeight = (screenH * 0.36).clamp(220.0, 300.0);
    final expandedHeight = (screenH * 0.56).clamp(320.0, 480.0);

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
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: _expanded ? expandedHeight : splitHeight,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFFE5E7EB),
        border: Border(
          bottom: BorderSide(color: Color(0xFFE5E7EB)),
        ),
      ),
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
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.torqx.consumer',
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
                                color: const Color(0xFF3B82F6).withValues(
                                  alpha: 0.32 - (t * 0.18),
                                ),
                              ),
                            ),
                            Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF2563EB),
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
                      width: 46,
                      height: 54,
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
                        color: Color(0xFF0038A8),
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
                    onTap: () => setState(() => _expanded = !_expanded),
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
                            _expanded
                                ? Icons.close_fullscreen_rounded
                                : Icons.open_in_full_rounded,
                            size: 14,
                            color: const Color(0xFF111827),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _expanded ? 'Split' : 'Expand',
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
            bottom: 4,
            right: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '© OpenStreetMap',
                style: TextStyle(
                  fontSize: 9.5,
                  color: Color(0xFF374151),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TeardropPin extends StatelessWidget {
  final Color color;
  final IconData icon;
  final bool selected;

  const _TeardropPin({
    required this.color,
    required this.icon,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 38,
      height: 46,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: 2,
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
          Transform.rotate(
            angle: -math.pi / 4,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color,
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
          Positioned(
            top: 5.5,
            child: Container(
              width: 19,
              height: 19,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 13,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
