import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import 'garage_finder_service.dart';

class EvChargingStation {
  final String id;
  final String name;
  final String operatorName;
  final String address;
  final double latitude;
  final double longitude;
  final double? distanceKm;
  final List<String> connectorTypes;
  final double? powerKw;
  final List<String> vehicleTypes;
  final bool is24x7;

  const EvChargingStation({
    required this.id,
    required this.name,
    required this.operatorName,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.distanceKm,
    required this.connectorTypes,
    this.powerKw,
    required this.vehicleTypes,
    this.is24x7 = false,
  });

  static double? _parseDouble(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString().trim());
  }

  static List<String> _parseStringList(dynamic val) {
    if (val is List) {
      return val
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const [];
  }

  factory EvChargingStation.fromMap(Map<String, dynamic> map) {
    final lat = _parseDouble(map['latitude'] ?? map['lat']) ?? 0.0;
    final lng = _parseDouble(map['longitude'] ?? map['lng']) ?? 0.0;
    return EvChargingStation(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? 'Public EV Charging Station').toString(),
      operatorName: (map['operator'] ?? '').toString().trim(),
      address: (map['address'] ?? 'OpenStreetMap Charging Location').toString(),
      latitude: lat,
      longitude: lng,
      distanceKm: _parseDouble(map['distance_km']),
      connectorTypes: _parseStringList(map['connector_types']),
      powerKw: _parseDouble(map['power_kw']),
      vehicleTypes: _parseStringList(map['vehicle_types']),
      is24x7: map['is_24x7'] == true || map['is_24x7'] == 1,
    );
  }

  bool get isFastDc {
    if (powerKw != null && powerKw! >= 20) return true;
    return connectorTypes.any((c) {
      final l = c.toLowerCase();
      return l.contains('ccs') || l.contains('chademo') || l.contains('dc');
    });
  }

  bool get isAcType2 {
    return connectorTypes.any((c) {
      final l = c.toLowerCase();
      return l.contains('type 2') || l.contains('ac');
    });
  }

  bool get supportsTwoWheeler {
    return vehicleTypes.any((v) => v.toLowerCase().contains('2-wheeler')) ||
        (powerKw != null && powerKw! <= 15);
  }
}

class EvChargingResult {
  final List<EvChargingStation> stations;
  final bool usedGps;
  final bool hasError;
  final GarageLocationStatus locationStatus;
  final String? locationNote;

  const EvChargingResult({
    required this.stations,
    required this.usedGps,
    this.hasError = false,
    this.locationStatus = GarageLocationStatus.unavailable,
    this.locationNote,
  });
}

class EvChargingService {
  EvChargingService._();
  static final EvChargingService instance = EvChargingService._();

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

  List<EvChargingStation> _recalculateDistances(
    List<EvChargingStation> stations,
    Position pos,
  ) {
    final updated = stations.map((s) {
      final meters = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        s.latitude,
        s.longitude,
      );
      return EvChargingStation(
        id: s.id,
        name: s.name,
        operatorName: s.operatorName,
        address: s.address,
        latitude: s.latitude,
        longitude: s.longitude,
        distanceKm: ((meters / 1000.0) * 10).round() / 10,
        connectorTypes: s.connectorTypes,
        powerKw: s.powerKw,
        vehicleTypes: s.vehicleTypes,
        is24x7: s.is24x7,
      );
    }).toList();

    updated.sort(
      (a, b) => (a.distanceKm ?? 99999).compareTo(b.distanceKm ?? 99999),
    );
    return updated;
  }

  List<EvChargingStation> _parsePayload(String body, Position pos) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final raw = decoded['stations'];
    if (raw is! List) return const [];
    final list = raw
        .whereType<Map>()
        .map((m) => EvChargingStation.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    return _recalculateDistances(list, pos);
  }

  Future<EvChargingResult> findNearbyStations({
    double radiusKm = 15,
    void Function(EvChargingResult preliminary)? onPreliminaryResult,
  }) async {
    EvChargingResult? prelimResult;
    Future<void>? prelimFetch;

    final loc = await _resolveLocation(
      onInstantLastKnown: (pos) {
        if (onPreliminaryResult == null) return;
        prelimFetch = () async {
          try {
            final uri = Uri.parse(
              '${ApiConfig.baseUrl}/ev-stations/nearby?lat=${pos.latitude}&lng=${pos.longitude}&radius=$radiusKm',
            );
            final resp =
                await http.get(uri).timeout(const Duration(seconds: 20));
            if (resp.statusCode == 200) {
              final parsed = _parsePayload(resp.body, pos);
              prelimResult = EvChargingResult(
                stations: parsed,
                usedGps: true,
                locationStatus: GarageLocationStatus.ready,
                locationNote:
                    'Showing EV chargers within ${radiusKm.toInt()} km of your location',
              );
              onPreliminaryResult(prelimResult!);
            }
          } catch (_) {}
        }();
      },
    );

    if (prelimFetch != null) {
      await prelimFetch;
    }

    final position = loc.fresh ?? loc.lastKnown;
    if (position == null) {
      return EvChargingResult(
        stations: const [],
        usedGps: false,
        locationStatus: loc.status,
      );
    }

    if (prelimResult != null) {
      return EvChargingResult(
        stations: _recalculateDistances(prelimResult!.stations, position),
        usedGps: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote:
            'Showing EV chargers within ${radiusKm.toInt()} km of your location',
      );
    }

    try {
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/ev-stations/nearby?lat=${position.latitude}&lng=${position.longitude}&radius=$radiusKm',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final parsed = _parsePayload(resp.body, position);
        return EvChargingResult(
          stations: parsed,
          usedGps: true,
          locationStatus: GarageLocationStatus.ready,
          locationNote:
              'Showing EV chargers within ${radiusKm.toInt()} km of your location',
        );
      }
    } catch (_) {}

    return const EvChargingResult(
      stations: [],
      usedGps: true,
      hasError: true,
      locationStatus: GarageLocationStatus.ready,
      locationNote:
          'Could not reach EV charging server. Check your internet connection and retry.',
    );
  }

  Future<bool> openDirections(EvChargingStation station) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${station.latitude},${station.longitude}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
