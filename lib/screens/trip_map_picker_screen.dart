import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class TripLocationPoint {
  final LatLng coords;
  final String label;

  const TripLocationPoint({
    required this.coords,
    required this.label,
  });
}

class _MapSearchHit {
  final String name;
  final String subtitle;
  final double lat;
  final double lng;

  const _MapSearchHit({
    required this.name,
    required this.subtitle,
    required this.lat,
    required this.lng,
  });

  String get shortLabel =>
      subtitle.isNotEmpty ? '$name, ${subtitle.split(',').first.trim()}' : name;
}

class TripMapPickerScreen extends StatefulWidget {
  final bool isRouteView;
  final String title;
  final LatLng? initialCenter;
  final TripLocationPoint? startPoint;
  final List<TripLocationPoint> stops;
  final TripLocationPoint? endPoint;
  final List<LatLng> routePoints;
  final VoidCallback? onOpenGoogleMaps;

  const TripMapPickerScreen({
    super.key,
    this.isRouteView = false,
    this.title = 'Pick Location',
    this.initialCenter,
    this.startPoint,
    this.stops = const [],
    this.endPoint,
    this.routePoints = const [],
    this.onOpenGoogleMaps,
  });

  @override
  State<TripMapPickerScreen> createState() => _TripMapPickerScreenState();
}

class _TripMapPickerScreenState extends State<TripMapPickerScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();

  late LatLng _currentCenter;
  String _resolvedLabel = '';
  bool _reversing = false;
  bool _locatingGps = false;

  Timer? _reverseDebounce;
  Timer? _searchDebounce;
  List<_MapSearchHit> _searchHits = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _currentCenter = widget.initialCenter ??
        widget.startPoint?.coords ??
        const LatLng(12.9716, 77.5946);
    _resolvedLabel =
        '${_currentCenter.latitude.toStringAsFixed(4)}, ${_currentCenter.longitude.toStringAsFixed(4)}';

    if (widget.isRouteView) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitRouteBounds());
    } else {
      _reverseGeocode(_currentCenter);
    }
  }

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _fitRouteBounds() {
    final pts = <LatLng>[
      ...widget.routePoints,
      if (widget.startPoint != null) widget.startPoint!.coords,
      ...widget.stops.map((s) => s.coords),
      if (widget.endPoint != null) widget.endPoint!.coords,
    ];
    if (pts.length < 2) return;
    try {
      final bounds = LatLngBounds.fromPoints(pts);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(44, 130, 44, 60),
        ),
      );
    } catch (_) {}
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    if (widget.isRouteView) return;
    _currentCenter = camera.center;
    if (!hasGesture) return;
    _reverseDebounce?.cancel();
    _reverseDebounce = Timer(const Duration(milliseconds: 450), () {
      _reverseGeocode(_currentCenter);
    });
  }

  Future<void> _reverseGeocode(LatLng latLng) async {
    if (!mounted) return;
    final fallback =
        '${latLng.latitude.toStringAsFixed(4)}, ${latLng.longitude.toStringAsFixed(4)}';
    setState(() => _reversing = true);
    try {
      final uri = Uri.parse(
        'https://photon.komoot.io/reverse?lat=${latLng.latitude}&lon=${latLng.longitude}&lang=en',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final features = (json['features'] as List?) ?? const [];
        if (features.isNotEmpty && features.first is Map) {
          final props = (features.first['properties'] as Map?) ?? const {};
          final name = (props['name'] ??
                  props['city'] ??
                  props['district'] ??
                  props['state'] ??
                  '')
              .toString()
              .trim();
          final city = (props['city'] ?? props['state'] ?? '').toString().trim();
          final label = [
            if (name.isNotEmpty) name,
            if (city.isNotEmpty && city != name) city,
          ].join(', ');
          if (label.isNotEmpty && mounted) {
            setState(() {
              _resolvedLabel = label;
              _reversing = false;
            });
            return;
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _resolvedLabel = fallback;
      _reversing = false;
    });
  }

  void _onSearchChanged(String q) {
    _searchDebounce?.cancel();
    final trimmed = q.trim();
    if (trimmed.length < 2) {
      setState(() {
        _searchHits = const [];
        _searching = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 320), () {
      _searchPhoton(trimmed);
    });
  }

  Future<void> _searchPhoton(String query) async {
    if (!mounted) return;
    setState(() => _searching = true);
    try {
      final uri = Uri.parse(
        'https://photon.komoot.io/api/?q=${Uri.encodeQueryComponent(query)}&limit=6&lang=en&lat=${_currentCenter.latitude.toStringAsFixed(4)}&lon=${_currentCenter.longitude.toStringAsFixed(4)}',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final features = (json['features'] as List?) ?? const [];
        final hits = features
            .whereType<Map>()
            .map((f) {
              final props = (f['properties'] as Map?) ?? const {};
              final cc = props['countrycode']?.toString().toUpperCase();
              if (cc != null && cc.isNotEmpty && cc != 'IN') return null;
              final coords =
                  ((f['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
              if (coords.length < 2) return null;
              final lng = (coords[0] as num?)?.toDouble();
              final lat = (coords[1] as num?)?.toDouble();
              if (lat == null || lng == null) return null;
              final name = (props['name'] ??
                      props['city'] ??
                      props['district'] ??
                      props['state'] ??
                      query)
                  .toString()
                  .trim();
              final sub = [
                if (props['city'] != null && props['city'].toString() != name)
                  props['city'].toString(),
                if (props['state'] != null) props['state'].toString(),
              ].join(', ');
              return _MapSearchHit(
                name: name,
                subtitle: sub,
                lat: lat,
                lng: lng,
              );
            })
            .whereType<_MapSearchHit>()
            .toList();
        if (!mounted) return;
        setState(() {
          _searchHits = hits;
          _searching = false;
        });
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _searching = false);
  }

  Future<void> _recenterGps() async {
    setState(() => _locatingGps = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (enabled) {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) {
          perm = await Geolocator.requestPermission();
        }
        if (perm == LocationPermission.whileInUse ||
            perm == LocationPermission.always) {
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 8),
            ),
          );
          final target = LatLng(pos.latitude, pos.longitude);
          _currentCenter = target;
          _mapController.move(target, 15);
          await _reverseGeocode(target);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _locatingGps = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _currentCenter,
              initialZoom: widget.isRouteView ? 10 : 14,
              onPositionChanged: _onMapPositionChanged,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.torqx.consumer',
              ),
              if (widget.isRouteView && widget.routePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: widget.routePoints,
                      strokeWidth: 4.5,
                      color: const Color(0xFF0038A8),
                    ),
                  ],
                ),
              if (widget.isRouteView)
                MarkerLayer(
                  markers: [
                    if (widget.startPoint != null)
                      Marker(
                        point: widget.startPoint!.coords,
                        width: 24,
                        height: 24,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF059669),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                        ),
                      ),
                    for (int i = 0; i < widget.stops.length; i++)
                      Marker(
                        point: widget.stops[i].coords,
                        width: 26,
                        height: 26,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    if (widget.endPoint != null)
                      Marker(
                        point: widget.endPoint!.coords,
                        width: 36,
                        height: 36,
                        child: const Icon(
                          Icons.location_pin,
                          color: Color(0xFF0038A8),
                          size: 36,
                        ),
                      ),
                  ],
                ),
            ],
          ),

          // Fixed Center Crosshair Pin in Pick Mode
          if (!widget.isRouteView)
            const IgnorePointer(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 36),
                  child: Icon(
                    Icons.location_pin,
                    color: Color(0xFF0038A8),
                    size: 42,
                  ),
                ),
              ),
            ),

          // Top Floating Bar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: widget.isRouteView
                  ? _buildRouteViewTopCard(context)
                  : _buildPickModeSearchBar(context),
            ),
          ),

          // Floating My GPS Button + Bottom Confirmation Card in Pick Mode
          if (!widget.isRouteView)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 16, bottom: 16),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 8,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _locatingGps ? null : _recenterGps,
                            child: Center(
                              child: _locatingGps
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Color(0xFF0038A8),
                                        ),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.my_location_rounded,
                                      color: Color(0xFF0038A8),
                                      size: 22,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black12,
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 18,
                                  color: Color(0xFF0038A8),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _reversing
                                        ? 'Resolving address...'
                                        : _resolvedLabel,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0038A8),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.of(context).pop(
                                    TripLocationPoint(
                                      coords: _currentCenter,
                                      label: _resolvedLabel,
                                    ),
                                  );
                                },
                                child: const Text(
                                  'Confirm Location',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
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

  Widget _buildPickModeSearchBar(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(color: Colors.black12, blurRadius: 10),
            ],
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Search place in India (${widget.title})',
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (_searchController.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  onPressed: () {
                    setState(() {
                      _searchController.clear();
                      _searchHits = const [];
                    });
                  },
                ),
            ],
          ),
        ),
        if (_searchHits.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 240),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(color: Colors.black12, blurRadius: 10),
              ],
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _searchHits.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, idx) {
                final hit = _searchHits[idx];
                return ListTile(
                  dense: true,
                  leading: const Icon(
                    Icons.location_on_outlined,
                    color: Color(0xFF0038A8),
                    size: 18,
                  ),
                  title: Text(
                    hit.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: hit.subtitle.isNotEmpty
                      ? Text(
                          hit.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        )
                      : null,
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    final target = LatLng(hit.lat, hit.lng);
                    setState(() {
                      _currentCenter = target;
                      _resolvedLabel = hit.shortLabel;
                      _searchController.text = hit.shortLabel;
                      _searchHits = const [];
                    });
                    _mapController.move(target, 14.5);
                  },
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildRouteViewTopCard(BuildContext context) {
    final stopsCount = widget.stops.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 10),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.startPoint?.label ?? 'Start'} → ${widget.endPoint?.label ?? 'Destination'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    if (stopsCount > 0)
                      Text(
                        '$stopsCount intermediate stop${stopsCount > 1 ? 's' : ''}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0038A8),
                    side: const BorderSide(color: Color(0xFF0038A8)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Edit Route',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
              ),
              if (widget.onOpenGoogleMaps != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: widget.onOpenGoogleMaps,
                    icon: const Icon(Icons.navigation_rounded, size: 16),
                    label: const Text(
                      'Open in Google Maps',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0038A8),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
