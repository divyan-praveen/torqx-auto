import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'torqx_muscle_car_loader.dart';

class PickedLocationResult {
  final double latitude;
  final double longitude;
  final String city;
  final String locality;

  const PickedLocationResult({
    required this.latitude,
    required this.longitude,
    required this.city,
    required this.locality,
  });
}

class LocationPickerMapSheet extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;
  final String? initialCity;
  final String? initialLocality;
  final String title;
  final String confirmLabel;

  const LocationPickerMapSheet({
    super.key,
    this.initialLat,
    this.initialLng,
    this.initialCity,
    this.initialLocality,
    this.title = 'Pin Vehicle Location',
    this.confirmLabel = 'Confirm Vehicle Location',
  });

  static Future<PickedLocationResult?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
    String? initialCity,
    String? initialLocality,
    String title = 'Pin Vehicle Location',
    String confirmLabel = 'Confirm Vehicle Location',
  }) {
    return showModalBottomSheet<PickedLocationResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.9,
        child: LocationPickerMapSheet(
          initialLat: initialLat,
          initialLng: initialLng,
          initialCity: initialCity,
          initialLocality: initialLocality,
          title: title,
          confirmLabel: confirmLabel,
        ),
      ),
    );
  }

  /// Reverse geocodes (lat, lng) into city & locality using OpenStreetMap Nominatim.
  static Future<({String city, String locality})> reverseGeocode(
    double lat,
    double lng,
  ) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&addressdetails=1',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'TorqXAuto/1.0 (https://torqxauto.in)'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final addr = (data['address'] as Map<String, dynamic>?) ?? const {};
        final city = (addr['city'] ??
                addr['town'] ??
                addr['state_district'] ??
                addr['county'] ??
                addr['state'] ??
                '')
            .toString()
            .trim();
        final locality = (addr['suburb'] ??
                addr['neighbourhood'] ??
                addr['quarter'] ??
                addr['city_district'] ??
                addr['village'] ??
                addr['road'] ??
                '')
            .toString()
            .trim();
        return (city: city, locality: locality);
      }
    } catch (_) {}
    return (city: '', locality: '');
  }

  @override
  State<LocationPickerMapSheet> createState() => _LocationPickerMapSheetState();
}

class _LocationPickerMapSheetState extends State<LocationPickerMapSheet> {
  final MapController _mapCtrl = MapController();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _panDebounce;
  Timer? _searchDebounce;

  late LatLng _center;
  String _city = '';
  String _locality = '';
  bool _resolving = false;
  bool _searching = false;
  bool _locatingGps = false;
  List<Map<String, dynamic>> _searchResults = [];

  @override
  void initState() {
    super.initState();
    _center = LatLng(
      widget.initialLat ?? 12.9716,
      widget.initialLng ?? 77.5946,
    );
    _city = widget.initialCity?.trim() ?? '';
    _locality = widget.initialLocality?.trim() ?? '';
    if (_city.isEmpty) {
      _resolveAddress(_center);
    }
  }

  @override
  void dispose() {
    _panDebounce?.cancel();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _mapCtrl.dispose();
    super.dispose();
  }

  Future<void> _resolveAddress(LatLng pos) async {
    setState(() => _resolving = true);
    final res = await LocationPickerMapSheet.reverseGeocode(
      pos.latitude,
      pos.longitude,
    );
    if (!mounted) return;
    setState(() {
      if (res.city.isNotEmpty) _city = res.city;
      _locality = res.locality;
      _resolving = false;
    });
  }

  Future<void> _searchPlaces(String query) async {
    final q = query.trim();
    if (q.length < 2) {
      setState(() {
        _searchResults = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?format=jsonv2&countrycodes=in&addressdetails=1&limit=6'
        '&q=${Uri.encodeQueryComponent(q)}',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'TorqXAuto/1.0 (https://torqxauto.in)'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
        final list = jsonDecode(res.body) as List<dynamic>;
        if (mounted) {
          setState(() {
            _searchResults = list.whereType<Map<String, dynamic>>().toList();
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _recenterToGps() async {
    setState(() => _locatingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location permission denied.')),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      final target = LatLng(pos.latitude, pos.longitude);
      _center = target;
      _mapCtrl.move(target, 16);
      await _resolveAddress(target);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not fetch current GPS location.')),
        );
      }
    } finally {
      if (mounted) setState(() => _locatingGps = false);
    }
  }

  void _selectSearchResult(Map<String, dynamic> item) {
    final lat = double.tryParse('${item['lat'] ?? ''}');
    final lon = double.tryParse('${item['lon'] ?? ''}');
    if (lat == null || lon == null) return;
    final addr = (item['address'] as Map<String, dynamic>?) ?? const {};
    final city = (addr['city'] ??
            addr['town'] ??
            addr['state_district'] ??
            addr['county'] ??
            addr['state'] ??
            '')
        .toString()
        .trim();
    final locality = (addr['suburb'] ??
            addr['neighbourhood'] ??
            addr['quarter'] ??
            addr['city_district'] ??
            addr['village'] ??
            addr['road'] ??
            '')
        .toString()
        .trim();

    final target = LatLng(lat, lon);
    setState(() {
      _center = target;
      if (city.isNotEmpty) _city = city;
      _locality = locality;
      _searchResults = [];
      _searchCtrl.clear();
    });
    FocusScope.of(context).unfocus();
    _mapCtrl.move(target, 15.5);
    if (city.isEmpty) {
      _resolveAddress(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final resolvedLabel = [
      if (_locality.isNotEmpty) _locality,
      if (_city.isNotEmpty) _city,
    ].join(', ');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (val) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(
                const Duration(milliseconds: 400),
                () => _searchPlaces(val),
              );
            },
            decoration: InputDecoration(
              hintText: 'Search area, locality, or city...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: TorqxMuscleCarLoader(compact: true, height: 22),
                    )
                  : (_searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchResults = []);
                          },
                        )
                      : null),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF3F4F6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF111827), width: 1.2),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Stack(
            children: [
              Container(
                color: const Color(0xFFE5E7EB),
                child: FlutterMap(
                  mapController: _mapCtrl,
                  options: MapOptions(
                    initialCenter: _center,
                    initialZoom: 15,
                    backgroundColor: const Color(0xFFE5E7EB),
                    onPositionChanged: (pos, hasGesture) {
                      _center = pos.center;
                      if (hasGesture) {
                        _panDebounce?.cancel();
                        _panDebounce = Timer(
                          const Duration(milliseconds: 450),
                          () => _resolveAddress(_center),
                        );
                      }
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.torqx.consumer',
                    ),
                  ],
                ),
              ),
              const IgnorePointer(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 34),
                    child: Icon(
                      Icons.location_pin,
                      size: 44,
                      color: Color(0xFFE11D48),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 12,
                bottom: 12,
                child: FloatingActionButton.small(
                  heroTag: 'my_gps_btn',
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF111827),
                  onPressed: _locatingGps ? null : _recenterToGps,
                  tooltip: 'My GPS',
                  child: _locatingGps
                      ? const TorqxMuscleCarLoader(compact: true, height: 22)
                      : const Icon(Icons.my_location_rounded),
                ),
              ),
              if (_searchResults.isNotEmpty)
                Positioned(
                  top: 0,
                  left: 14,
                  right: 14,
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.white,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _searchResults.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final item = _searchResults[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.place_outlined,
                              color: Color(0xFF111827),
                              size: 20,
                            ),
                            title: Text(
                              (item['display_name'] ?? '').toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            onTap: () => _selectSearchResult(item),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.location_on_rounded,
                    size: 18,
                    color: Color(0xFF059669),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _resolving
                          ? 'Resolving address...'
                          : (resolvedLabel.isNotEmpty
                              ? resolvedLabel
                              : '${_center.latitude.toStringAsFixed(4)}, ${_center.longitude.toStringAsFixed(4)}'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop(
                      PickedLocationResult(
                        latitude: _center.latitude,
                        longitude: _center.longitude,
                        city: _city.isNotEmpty ? _city : 'Bengaluru',
                        locality: _locality,
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF111827),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    widget.confirmLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
