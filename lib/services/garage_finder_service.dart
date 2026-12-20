import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import 'local_api_cache_service.dart';

class NearbyGarage {
  final int id;
  final String name;
  final String address;
  final String phone;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;
  final String vehicleCategories;
  final String serviceSpecializations;
  final bool isVerified;

  const NearbyGarage({
    required this.id,
    required this.name,
    required this.address,
    required this.phone,
    this.latitude,
    this.longitude,
    this.distanceKm,
    required this.vehicleCategories,
    required this.serviceSpecializations,
    this.isVerified = false,
  });

  bool get hasRealStreetAddress {
    final trimmed = address.trim();
    return trimmed.length >= 10 &&
        !trimmed.toLowerCase().contains('address available on call');
  }

  static double? _parseDouble(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString().trim());
  }

  factory NearbyGarage.fromMap(Map<String, dynamic> map) {
    final rawLat = _parseDouble(map['latitude'] ?? map['lat']);
    final rawLng = _parseDouble(map['longitude'] ?? map['lng']);
    final validCoords = rawLat != null &&
        rawLng != null &&
        rawLat.isFinite &&
        rawLng.isFinite &&
        rawLat != 0 &&
        rawLng != 0;
    final dist = _parseDouble(map['distance_km'] ?? map['distance']);
    final ownerId = (map['owner_id'] as num?)?.toInt() ??
        int.tryParse((map['owner_id'] ?? '').toString()) ??
        0;
    final isVerified = map['is_verified'] == true ||
        map['is_verified'] == 1 ||
        ownerId > 0;
    final localityParts = [
      map['address']?.toString(),
      map['locality']?.toString(),
      map['city']?.toString(),
      map['district']?.toString(),
      map['state']?.toString(),
    ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();

    return NearbyGarage(
      id: (map['id'] as num?)?.toInt() ?? 0,
      name: (map['garage_name'] ?? map['name'] ?? 'TorqX Garage').toString(),
      address: localityParts.isNotEmpty
          ? localityParts.join(', ')
          : 'Address available on call',
      phone: (map['phone'] ?? map['mobile'] ?? '').toString(),
      latitude: validCoords ? rawLat : null,
      longitude: validCoords ? rawLng : null,
      distanceKm: dist,
      vehicleCategories:
          (map['vehicle_categories'] ?? '2-Wheeler, 4-Wheeler').toString(),
      serviceSpecializations: (map['service_specializations'] ?? '').toString(),
      isVerified: isVerified,
    );
  }
}

enum GarageLocationStatus {
  ready,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
}

class GarageSearchResult {
  final List<NearbyGarage> garages;
  final bool usedGps;
  final bool hasError;
  final GarageLocationStatus locationStatus;
  final String? locationNote;
  final double? userLat;
  final double? userLng;

  const GarageSearchResult({
    required this.garages,
    required this.usedGps,
    this.hasError = false,
    this.locationStatus = GarageLocationStatus.unavailable,
    this.locationNote,
    this.userLat,
    this.userLng,
  });
}

class GarageFinderService {
  GarageFinderService._();
  static final GarageFinderService instance = GarageFinderService._();

  Future<({GarageLocationStatus status, Position? lastKnown, Position? fresh})>
      _resolveLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 6));
      if (!serviceEnabled) {
        return (
          status: GarageLocationStatus.serviceDisabled,
          lastKnown: null,
          fresh: null,
        );
      }

      var permission = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 6));
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission()
            .timeout(const Duration(seconds: 15));
      }
      if (permission == LocationPermission.denied) {
        return (
          status: GarageLocationStatus.permissionDenied,
          lastKnown: null,
          fresh: null,
        );
      }
      if (permission == LocationPermission.deniedForever) {
        return (
          status: GarageLocationStatus.permissionDeniedForever,
          lastKnown: null,
          fresh: null,
        );
      }

      Position? fresh;
      try {
        fresh = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        ).timeout(const Duration(seconds: 12));
      } catch (_) {}

      Position? lastKnown;
      if (fresh == null) {
        try {
          lastKnown = await Geolocator.getLastKnownPosition()
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      final best = fresh ?? lastKnown;
      return (
        status: best != null
            ? GarageLocationStatus.ready
            : GarageLocationStatus.unavailable,
        lastKnown: lastKnown,
        fresh: best,
      );
    } catch (_) {
      return (
        status: GarageLocationStatus.unavailable,
        lastKnown: null,
        fresh: null,
      );
    }
  }

  List<NearbyGarage> recalculateDistances(
    List<NearbyGarage> garages,
    Position pos,
  ) {
    final updated = garages.map((g) {
      if (g.latitude != null &&
          g.longitude != null &&
          g.latitude != 0 &&
          g.longitude != 0) {
        final meters = Geolocator.distanceBetween(
          pos.latitude,
          pos.longitude,
          g.latitude!,
          g.longitude!,
        );
        return NearbyGarage(
          id: g.id,
          name: g.name,
          address: g.address,
          phone: g.phone,
          latitude: g.latitude,
          longitude: g.longitude,
          distanceKm: ((meters / 1000.0) * 10).round() / 10,
          vehicleCategories: g.vehicleCategories,
          serviceSpecializations: g.serviceSpecializations,
          isVerified: g.isVerified,
        );
      }
      return NearbyGarage(
        id: g.id,
        name: g.name,
        address: g.address,
        phone: g.phone,
        latitude: g.latitude,
        longitude: g.longitude,
        distanceKm: null,
        vehicleCategories: g.vehicleCategories,
        serviceSpecializations: g.serviceSpecializations,
        isVerified: g.isVerified,
      );
    }).toList();

    updated.sort((a, b) {
      final da = a.distanceKm ?? 99999;
      final db = b.distanceKm ?? 99999;
      return da.compareTo(db);
    });
    return updated;
  }

  NearbyGarage _withDistance(NearbyGarage g, double? distanceKm) {
    return NearbyGarage(
      id: g.id,
      name: g.name,
      address: g.address,
      phone: g.phone,
      latitude: g.latitude,
      longitude: g.longitude,
      distanceKm: distanceKm,
      vehicleCategories: g.vehicleCategories,
      serviceSpecializations: g.serviceSpecializations,
      isVerified: g.isVerified,
    );
  }

  Future<List<NearbyGarage>> _applyOsrmRoadDistances(
    List<NearbyGarage> garages,
    Position pos,
  ) async {
    final withCoords = garages
        .where(
          (g) =>
              g.latitude != null &&
              g.longitude != null &&
              g.latitude != 0 &&
              g.longitude != 0,
        )
        .toList();
    if (withCoords.isEmpty) return garages;

    final topCount = withCoords.length > 40 ? 40 : withCoords.length;
    final top = withCoords.sublist(0, topCount);

    final roadMap = <int, double>{};
    const batchSize = 30;
    final futures = <Future<void>>[];

    for (var start = 0; start < top.length; start += batchSize) {
      final end =
          (start + batchSize) > top.length ? top.length : (start + batchSize);
      final slice = top.sublist(start, end);
      futures.add(() async {
        try {
          final destCoords =
              slice.map((g) => '${g.longitude},${g.latitude}').join(';');
          final uri = Uri.parse(
            'https://router.project-osrm.org/table/v1/driving/${pos.longitude},${pos.latitude};$destCoords?sources=0&annotations=distance',
          );
          final resp = await http.get(uri).timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final decoded = jsonDecode(resp.body);
            if (decoded is Map<String, dynamic> &&
                decoded['distances'] is List &&
                (decoded['distances'] as List).isNotEmpty) {
              final row = (decoded['distances'] as List).first;
              if (row is List) {
                for (var i = 0;
                    i < slice.length && (i + 1) < row.length;
                    i++) {
                  final val = row[i + 1];
                  if (val is num && val.isFinite && val > 0) {
                    roadMap[slice[i].id] = double.parse(
                      (val.toDouble() / 1000.0).toStringAsFixed(1),
                    );
                  }
                }
              }
            }
          }
        } catch (_) {
          // Fall back gracefully to straight-line Haversine distances
        }
      }());
    }

    await Future.wait(futures);
    if (roadMap.isEmpty) return garages;

    final updated = garages.map((g) {
      final roadKm = roadMap[g.id];
      return roadKm != null ? _withDistance(g, roadKm) : g;
    }).toList();

    updated.sort((a, b) {
      final da = a.distanceKm ?? 99999;
      final db = b.distanceKm ?? 99999;
      return da.compareTo(db);
    });
    return updated;
  }

  Future<GarageSearchResult?> getCachedNearbyGarages() async {
    try {
      final raw = await LocalApiCacheService.instance.getCached('sos_nearby');
      if (raw == null || raw.trim().isEmpty) return null;
      Position? pos;
      try {
        pos = await Geolocator.getLastKnownPosition()
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
      final parsed = _parseGaragesPayload(raw, pos);
      if (parsed.isEmpty) return null;
      return GarageSearchResult(
        garages: parsed,
        usedGps: pos != null,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'Showing saved garages...',
        userLat: pos?.latitude ?? parsed.first.latitude,
        userLng: pos?.longitude ?? parsed.first.longitude,
      );
    } catch (_) {
      return null;
    }
  }

  Future<GarageSearchResult> findNearbyGarages({
    double radiusKm = 15,
  }) async {
    final loc = await _resolveLocation();
    final position = loc.fresh ?? loc.lastKnown;

    if (position == null) {
      return GarageSearchResult(
        garages: const [],
        usedGps: false,
        locationStatus: loc.status,
      );
    }

    final nearbyUri = Uri.parse(
      '${ApiConfig.baseUrl}/garages/nearby?lat=${position.latitude}&lng=${position.longitude}&radius=$radiusKm',
    );
    try {
      final resp =
          await http.get(nearbyUri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final parsed = _parseGaragesPayload(resp.body, position);
        if (parsed.isNotEmpty) {
          await LocalApiCacheService.instance.putCached('sos_nearby', resp.body);
          final withRoad = await _applyOsrmRoadDistances(parsed, position);
          return GarageSearchResult(
            garages: withRoad,
            usedGps: true,
            locationStatus: GarageLocationStatus.ready,
            locationNote: 'Showing garages sorted by nearest GPS location',
            userLat: position.latitude,
            userLng: position.longitude,
          );
        }
      }
    } catch (_) {}

    // Fallback to general garages directory endpoint using live GPS coordinates
    try {
      final fallbackUri = Uri.parse('${ApiConfig.baseUrl}/garages');
      final resp =
          await http.get(fallbackUri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final parsed = _parseGaragesPayload(resp.body, position);
        if (parsed.isNotEmpty) {
          await LocalApiCacheService.instance.putCached('sos_nearby', resp.body);
        }
        final withRoad = await _applyOsrmRoadDistances(parsed, position);
        return GarageSearchResult(
          garages: withRoad,
          usedGps: true,
          locationStatus: GarageLocationStatus.ready,
          locationNote: 'Showing garages sorted by nearest GPS location',
          userLat: position.latitude,
          userLng: position.longitude,
        );
      }
    } catch (_) {}

    try {
      final cachedRaw =
          await LocalApiCacheService.instance.getCached('sos_nearby');
      if (cachedRaw != null && cachedRaw.trim().isNotEmpty) {
        final parsed = _parseGaragesPayload(cachedRaw, position);
        if (parsed.isNotEmpty) {
          final withRoad = await _applyOsrmRoadDistances(parsed, position);
          return GarageSearchResult(
            garages: withRoad,
            usedGps: true,
            locationStatus: GarageLocationStatus.ready,
            locationNote: 'Showing saved garages • Offline',
            userLat: position.latitude,
            userLng: position.longitude,
          );
        }
      }
    } catch (_) {}

    return GarageSearchResult(
      garages: const [],
      usedGps: true,
      hasError: true,
      locationStatus: GarageLocationStatus.ready,
      locationNote:
          'Could not reach server. Check your internet connection and retry.',
      userLat: position.latitude,
      userLng: position.longitude,
    );
  }

  List<NearbyGarage> _parseGaragesPayload(String body, Position? pos) {
    final decoded = jsonDecode(body);
    List<dynamic> rawList = const [];
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map<String, dynamic>) {
      final candidate =
          decoded['garages'] ?? decoded['data'] ?? decoded['results'];
      if (candidate is List) {
        rawList = candidate;
      }
    }

    final list = rawList
        .whereType<Map>()
        .map((m) {
          final g = NearbyGarage.fromMap(Map<String, dynamic>.from(m));
          if (pos != null &&
              g.latitude != null &&
              g.longitude != null &&
              g.latitude != 0 &&
              g.longitude != 0) {
            final meters = Geolocator.distanceBetween(
              pos.latitude,
              pos.longitude,
              g.latitude!,
              g.longitude!,
            );
            return NearbyGarage(
              id: g.id,
              name: g.name,
              address: g.address,
              phone: g.phone,
              latitude: g.latitude,
              longitude: g.longitude,
              distanceKm: ((meters / 1000.0) * 10).round() / 10,
              vehicleCategories: g.vehicleCategories,
              serviceSpecializations: g.serviceSpecializations,
              isVerified: g.isVerified,
            );
          }
          return g;
        })
        .toList();

    list.sort((a, b) {
      final da = a.distanceKm ?? 99999;
      final db = b.distanceKm ?? 99999;
      return da.compareTo(db);
    });
    return list;
  }

  Future<bool> callGarage(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: cleaned);
    return launchUrl(uri);
  }

  Future<bool> navigateToGarage(NearbyGarage garage) async {
    final Uri uri;
    if (garage.latitude != null &&
        garage.longitude != null &&
        garage.latitude != 0 &&
        garage.longitude != 0) {
      uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${garage.latitude},${garage.longitude}',
      );
    } else {
      final query = Uri.encodeComponent('${garage.name}, ${garage.address}');
      uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$query');
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
