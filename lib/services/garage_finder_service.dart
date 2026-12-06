import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';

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
        (rawLat != 0 || rawLng != 0);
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

  const GarageSearchResult({
    required this.garages,
    required this.usedGps,
    this.hasError = false,
    this.locationStatus = GarageLocationStatus.unavailable,
    this.locationNote,
  });
}

class GarageFinderService {
  GarageFinderService._();
  static final GarageFinderService instance = GarageFinderService._();

  Future<({GarageLocationStatus status, Position? lastKnown, Position? fresh})>
      _resolveLocation({
    void Function(Position pos)? onInstantLastKnown,
  }) async {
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

      Position? lastKnown;
      try {
        lastKnown = await Geolocator.getLastKnownPosition()
            .timeout(const Duration(seconds: 3));
        if (lastKnown != null && onInstantLastKnown != null) {
          onInstantLastKnown(lastKnown);
        }
      } catch (_) {}

      Position? fresh;
      try {
        fresh = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        ).timeout(const Duration(seconds: 8));
      } catch (_) {}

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
      if (g.hasRealStreetAddress &&
          g.latitude != null &&
          g.longitude != null &&
          (g.latitude != 0 || g.longitude != 0)) {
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
        latitude: g.hasRealStreetAddress ? g.latitude : null,
        longitude: g.hasRealStreetAddress ? g.longitude : null,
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

  Future<GarageSearchResult> findNearbyGarages({
    double radiusKm = 15,
    void Function(GarageSearchResult preliminary)? onPreliminaryResult,
  }) async {
    GarageSearchResult? prelimResult;
    Future<void>? prelimFetch;

    final loc = await _resolveLocation(
      onInstantLastKnown: (pos) {
        if (onPreliminaryResult == null) return;
        prelimFetch = () async {
          try {
            final uri = Uri.parse(
              '${ApiConfig.baseUrl}/garages/nearby?lat=${pos.latitude}&lng=${pos.longitude}&radius=$radiusKm',
            );
            final resp =
                await http.get(uri).timeout(const Duration(seconds: 20));
            if (resp.statusCode == 200) {
              final parsed = _parseGaragesPayload(resp.body, pos);
              if (parsed.isNotEmpty) {
                prelimResult = GarageSearchResult(
                  garages: parsed,
                  usedGps: true,
                  locationStatus: GarageLocationStatus.ready,
                  locationNote:
                      'Showing garages sorted by nearest GPS location',
                );
                onPreliminaryResult(prelimResult!);
              }
            }
          } catch (_) {}
        }();
      },
    );

    if (prelimFetch != null) {
      await prelimFetch;
    }

    final position = loc.fresh ?? loc.lastKnown;
    if (prelimResult != null && position != null) {
      return GarageSearchResult(
        garages: recalculateDistances(prelimResult!.garages, position),
        usedGps: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'Showing garages sorted by nearest GPS location',
      );
    }

    if (position != null) {
      final nearbyUri = Uri.parse(
        '${ApiConfig.baseUrl}/garages/nearby?lat=${position.latitude}&lng=${position.longitude}&radius=$radiusKm',
      );
      try {
        final resp =
            await http.get(nearbyUri).timeout(const Duration(seconds: 20));
        if (resp.statusCode == 200) {
          final parsed = _parseGaragesPayload(resp.body, position);
          if (parsed.isNotEmpty) {
            return GarageSearchResult(
              garages: parsed,
              usedGps: true,
              locationStatus: GarageLocationStatus.ready,
              locationNote:
                  'Showing garages sorted by nearest GPS location',
            );
          }
        }
      } catch (_) {}
    }

    // Fallback to general garages directory endpoint
    try {
      final fallbackUri = Uri.parse('${ApiConfig.baseUrl}/garages');
      final resp =
          await http.get(fallbackUri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final parsed = _parseGaragesPayload(resp.body, position);
        return GarageSearchResult(
          garages: parsed,
          usedGps: position != null,
          locationStatus: loc.status,
          locationNote: position != null
              ? 'Showing garages sorted by nearest GPS location'
              : null,
        );
      }
    } catch (_) {}

    return GarageSearchResult(
      garages: const [],
      usedGps: position != null,
      hasError: true,
      locationStatus: loc.status,
      locationNote:
          'Could not reach server. Check your internet connection and retry.',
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
          if (!g.hasRealStreetAddress) {
            return NearbyGarage(
              id: g.id,
              name: g.name,
              address: g.address,
              phone: g.phone,
              latitude: null,
              longitude: null,
              distanceKm: null,
              vehicleCategories: g.vehicleCategories,
              serviceSpecializations: g.serviceSpecializations,
              isVerified: g.isVerified,
            );
          }
          if (pos != null &&
              g.latitude != null &&
              g.longitude != null &&
              (g.latitude != 0 || g.longitude != 0)) {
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
    if (garage.latitude != null && garage.longitude != null) {
      uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${garage.latitude},${garage.longitude}',
      );
    } else {
      final query = Uri.encodeComponent('${garage.name} ${garage.address}');
      uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$query');
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
