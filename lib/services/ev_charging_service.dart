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
  final String? powerKwDisplay;
  final List<String> vehicleTypes;
  final bool is24x7;
  final bool isGovt;
  final String chargerCodes;
  final String source;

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
    this.powerKwDisplay,
    required this.vehicleTypes,
    this.is24x7 = false,
    this.isGovt = false,
    this.chargerCodes = '',
    this.source = 'overpass',
  });

  static double? _parseDouble(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(val.toString().trim());
    return match != null ? double.tryParse(match.group(0)!) : null;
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
      powerKwDisplay: map['power_kw_display']?.toString(),
      vehicleTypes: _parseStringList(map['vehicle_types']),
      is24x7: map['is_24x7'] == true || map['is_24x7'] == 1,
      isGovt: map['is_govt'] == true || map['is_govt'] == 1,
      chargerCodes: (map['charger_codes'] ?? '').toString().trim(),
      source: (map['source'] ?? 'overpass').toString(),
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
        powerKwDisplay: s.powerKwDisplay,
        vehicleTypes: s.vehicleTypes,
        is24x7: s.is24x7,
        isGovt: s.isGovt,
        chargerCodes: s.chargerCodes,
        source: s.source,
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

  List<EvChargingStation> _parseOverpassPayload(String body, Position pos) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final elements = decoded['elements'];
    if (elements is! List) return const [];

    final list = <EvChargingStation>[];
    for (final rawEl in elements) {
      if (rawEl is! Map) continue;
      final el = Map<String, dynamic>.from(rawEl);
      final lat = EvChargingStation._parseDouble(el['lat']);
      final lng = EvChargingStation._parseDouble(el['lon']);
      if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
        continue;
      }

      final rawTags = el['tags'];
      final tags = rawTags is Map
          ? Map<String, dynamic>.from(rawTags)
          : const <String, dynamic>{};

      final operatorName =
          (tags['operator'] ?? tags['brand'] ?? tags['network'] ?? '')
              .toString()
              .trim();
      final rawName = (tags['name'] ?? '').toString().trim();
      final name = rawName.isNotEmpty
          ? rawName
          : '${operatorName.isNotEmpty ? operatorName : 'Public'} EV Charging Station';

      final addrParts = [
        tags['addr:housenumber'],
        tags['addr:street'],
        tags['addr:suburb'] ?? tags['addr:neighbourhood'],
        tags['addr:city'] ?? tags['addr:town'] ?? tags['addr:district'],
        tags['addr:state'],
      ]
          .map((s) => (s ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final address = addrParts.isNotEmpty
          ? addrParts.join(', ')
          : ((tags['addr:full'] ?? '').toString().trim().isNotEmpty
              ? tags['addr:full'].toString().trim()
              : 'OpenStreetMap Charging Location');

      final connectors = <String>{};
      double? maxKw;
      for (final entry in tags.entries) {
        final lk = entry.key.toLowerCase();
        final lv = entry.value.toString().toLowerCase();
        if (lk.startsWith('socket:')) {
          final parts = lk.split(':');
          final socketKey = parts.length > 1 ? parts[1] : '';
          if (parts.length == 2 && lv != 'no') {
            if (socketKey.contains('ccs') || socketKey == 'type2_combo') {
              connectors.add('CCS2');
            } else if (socketKey == 'type2') {
              connectors.add('Type 2 AC');
            } else if (socketKey == 'chademo') {
              connectors.add('CHAdeMO');
            } else if (socketKey.contains('bharat_dc')) {
              connectors.add('Bharat DC-001');
            } else if (socketKey.contains('bharat_ac') ||
                socketKey == 'schuko' ||
                socketKey.contains('type1')) {
              connectors.add('AC Socket');
            }
          }
          if (parts.length > 2 && parts[2] == 'output') {
            final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(lv);
            if (m != null) {
              final kw = double.tryParse(m.group(1)!);
              if (kw != null && (maxKw == null || kw > maxKw)) maxKw = kw;
            }
          }
        }
      }
      if (connectors.isEmpty) {
        connectors.add(maxKw != null && maxKw >= 20 ? 'CCS2' : 'Type 2 AC');
      }

      final vehicleTypes = <String>[];
      if (tags['motorcycle'] == 'yes' ||
          tags['scooter'] == 'yes' ||
          tags['moped'] == 'yes' ||
          tags['bicycle'] == 'yes') {
        vehicleTypes.add('2-Wheeler');
      }
      if (tags['motorcar'] == 'yes' || tags['car'] == 'yes') {
        vehicleTypes.add('4-Wheeler');
      }
      if (vehicleTypes.isEmpty) {
        vehicleTypes.addAll(const ['4-Wheeler', '2-Wheeler']);
      }

      list.add(
        EvChargingStation(
          id: '${el['type'] ?? 'node'}-${el['id'] ?? ''}',
          name: name,
          operatorName: operatorName,
          address: address,
          latitude: lat,
          longitude: lng,
          connectorTypes: connectors.toList(),
          powerKw: maxKw,
          vehicleTypes: vehicleTypes,
          is24x7: (tags['opening_hours'] ?? '').toString().trim() == '24/7',
        ),
      );
    }

    return _recalculateDistances(list, pos);
  }

  String _normalizeDirectoryStandard(String raw) {
    final s = raw.trim().toUpperCase();
    if (s.contains('CCS')) return 'CCS2';
    if (s.contains('CHADEMO')) return 'CHAdeMO';
    if (s.contains('LEV_DC')) return 'LEV DC';
    if (s.contains('LEV_AC')) return 'LEV AC';
    if (s.contains('BHARAT_DC')) return 'Bharat DC-001';
    if (s.contains('BHARAT_AC')) return 'Bharat AC-001';
    if (s.contains('TYPE_2') || s.contains('TYPE2') || s == 'AC_TYPE_2') {
      return 'Type 2 AC';
    }
    return raw.trim();
  }

  List<EvChargingStation> _parseBeeDirectoryPayload(
    String body,
    Position pos,
  ) {
    final decoded = jsonDecode(body);
    List<dynamic>? rawList;
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map<String, dynamic>) {
      if (decoded['data'] is List) {
        rawList = decoded['data'] as List;
      } else if (decoded['stations'] is List) {
        rawList = decoded['stations'] as List;
      }
    }
    if (rawList == null) return const [];

    final list = <EvChargingStation>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final s = Map<String, dynamic>.from(item);
      final lat = EvChargingStation._parseDouble(s['lat'] ?? s['latitude']);
      final lng = EvChargingStation._parseDouble(s['lng'] ?? s['longitude']);
      if (lat == null ||
          lng == null ||
          !lat.isFinite ||
          !lng.isFinite ||
          lat == 0 ||
          lng == 0) {
        continue;
      }

      final opRaw = (s['operator'] ?? s['cpo_name'] ?? '').toString().trim();
      final operatorName = opRaw.isNotEmpty ? opRaw : 'Public Network';
      final rawName = (s['name'] ?? s['station_name'] ?? '').toString().trim();
      final name = rawName.isNotEmpty
          ? rawName
          : '$operatorName EV Charging Station';

      final addrParts = [s['address'], s['locality'], s['city']]
          .map((e) => (e ?? '').toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final fallbackParts = [s['district'], s['state']]
          .map((e) => (e ?? '').toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final address = addrParts.isNotEmpty
          ? addrParts.join(', ')
          : (fallbackParts.isNotEmpty
              ? fallbackParts.join(', ')
              : 'India EV Charging Location');

      final rawStds = s['standards'] is List
          ? (s['standards'] as List)
          : (s['connector_types'] is List
              ? (s['connector_types'] as List)
              : const []);
      final connectors = <String>{};
      for (final st in rawStds) {
        final norm = _normalizeDirectoryStandard(st.toString());
        if (norm.isNotEmpty) connectors.add(norm);
      }

      final powerKw =
          EvChargingStation._parseDouble(s['max_power_kw'] ?? s['power_kw']);
      if (connectors.isEmpty) {
        connectors.add(powerKw != null && powerKw >= 20 ? 'CCS2' : 'Type 2 AC');
      }

      final classes = s['vehicle_classes'] is List
          ? (s['vehicle_classes'] as List)
              .map((e) => e.toString().toLowerCase())
              .toList()
          : const <String>[];
      final stdUpper =
          rawStds.map((e) => e.toString().toUpperCase()).toList();

      final vehicleSet = <String>{};
      if (classes.any((c) =>
              c.contains('two') ||
              c.contains('2w') ||
              c.contains('scooter') ||
              c.contains('bike')) ||
          stdUpper.any((st) => st.contains('LEV_AC') || st.contains('LEV_DC'))) {
        vehicleSet.add('2-Wheeler');
      }
      if (classes.any((c) =>
              c.contains('car') || c.contains('four') || c.contains('4w')) ||
          stdUpper.any((st) => st.contains('CCS') || st.contains('CHADEMO'))) {
        vehicleSet.add('4-Wheeler');
      }
      if (vehicleSet.isEmpty) {
        vehicleSet.addAll(const ['2-Wheeler', '4-Wheeler']);
      }

      list.add(
        EvChargingStation(
          id: 'bee-${s['id'] ?? '${lat.toStringAsFixed(5)}-${lng.toStringAsFixed(5)}'}',
          name: name,
          operatorName: operatorName,
          address: address,
          latitude: lat,
          longitude: lng,
          connectorTypes: connectors.toList(),
          powerKw: powerKw,
          vehicleTypes: vehicleSet.toList(),
          source: 'bee_directory',
        ),
      );
    }

    return _recalculateDistances(list, pos);
  }

  Future<({List<EvChargingStation>? stations, String? error})>
      _fetchFromBackendOrOverpass(Position pos, double radiusKm) async {
    String? lastError;

    // 1. Primary: TorqX Backend (with 20s timeout for Render cold starts)
    try {
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/ev-stations/nearby?lat=${pos.latitude}&lng=${pos.longitude}&radius=$radiusKm',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final source = decoded is Map ? decoded['source'] : null;
        final parsed = _parsePayload(resp.body, pos);
        if (parsed.isNotEmpty || source != 'fallback') {
          return (stations: parsed, error: null);
        }
        lastError = 'Backend EV directory mirrors busy';
      } else {
        lastError = 'Backend returned HTTP ${resp.statusCode}';
      }
    } catch (e) {
      lastError = 'Backend error: $e';
    }

    // 2. Direct Client Fallback: India EV Public Directory API + Overpass mirrors in parallel
    Future<List<EvChargingStation>?> fetchDirectoryFallback() async {
      try {
        final dirUri = Uri.parse(
          'https://ev-charging-stations-api.vercel.app/v1/stations/near?lat=${pos.latitude}&lng=${pos.longitude}&radius=12&limit=50',
        );
        final resp = await http.get(
          dirUri,
          headers: const {'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200) {
          return _parseBeeDirectoryPayload(resp.body, pos);
        }
        lastError = 'EV Directory returned HTTP ${resp.statusCode}';
      } catch (e) {
        lastError = 'EV Directory fallback error: $e';
      }
      return null;
    }

    Future<List<EvChargingStation>?> fetchOverpassFallback() async {
      final radiusMeters = (radiusKm * 1000).round();
      final query =
          '[out:json][timeout:6];node["amenity"="charging_station"](around:$radiusMeters,${pos.latitude},${pos.longitude});out body;';
      const mirrors = [
        'https://overpass.kumi.systems/api/interpreter',
        'https://overpass-api.de/api/interpreter',
        'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
      ];

      for (final mirror in mirrors) {
        try {
          final resp = await http
              .post(
                Uri.parse(mirror),
                headers: {
                  'Content-Type': 'application/x-www-form-urlencoded',
                  'User-Agent':
                      'TorqXAuto-EVFinder/1.0 (https://torqx-backend.onrender.com; support@torqxauto.com)',
                  'Accept': 'application/json, text/plain, */*',
                  'Referer': 'https://torqx-backend.onrender.com/',
                },
                body: 'data=${Uri.encodeQueryComponent(query)}',
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            return _parseOverpassPayload(resp.body, pos);
          }
          lastError = 'Overpass ($mirror) returned HTTP ${resp.statusCode}';
        } catch (e) {
          lastError = 'Overpass fallback error: $e';
        }
      }
      return null;
    }

    final results = await Future.wait([
      fetchDirectoryFallback(),
      fetchOverpassFallback(),
    ]);
    final dirStations = results[0];
    final osmStations = results[1];

    if (dirStations != null || osmStations != null) {
      final merged = <EvChargingStation>[...?dirStations];
      for (final osm in osmStations ?? const <EvChargingStation>[]) {
        final isDuplicate = merged.any((existing) {
          final meters = Geolocator.distanceBetween(
            existing.latitude,
            existing.longitude,
            osm.latitude,
            osm.longitude,
          );
          return meters <= 60;
        });
        if (!isDuplicate) {
          merged.add(osm);
        }
      }
      return (stations: _recalculateDistances(merged, pos), error: null);
    }

    return (stations: null, error: lastError);
  }

  Future<EvChargingResult> findNearbyStations({
    double radiusKm = 12,
    double? customLat,
    double? customLng,
    String? customLabel,
    void Function(EvChargingResult preliminary)? onPreliminaryResult,
  }) async {
    if (customLat != null && customLng != null) {
      final customPos = Position(
        latitude: customLat,
        longitude: customLng,
        timestamp: DateTime.now(),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
      final res = await _fetchFromBackendOrOverpass(customPos, radiusKm);
      if (res.stations != null) {
        final label = (customLabel ?? '').trim().isNotEmpty
            ? customLabel!.trim()
            : 'Selected City';
        return EvChargingResult(
          stations: res.stations!,
          usedGps: true,
          locationStatus: GarageLocationStatus.ready,
          locationNote:
              'Showing EV chargers within ${radiusKm.toInt()} km of $label',
        );
      }
      return EvChargingResult(
        stations: const [],
        usedGps: true,
        hasError: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote:
            res.error ?? 'Could not load nearby EV charging stations.',
      );
    }

    EvChargingResult? prelimResult;
    Future<void>? prelimFetch;

    final loc = await _resolveLocation(
      onInstantLastKnown: (pos) {
        if (onPreliminaryResult == null) return;
        prelimFetch = () async {
          final res = await _fetchFromBackendOrOverpass(pos, radiusKm);
          if (res.stations != null) {
            prelimResult = EvChargingResult(
              stations: res.stations!,
              usedGps: true,
              locationStatus: GarageLocationStatus.ready,
              locationNote:
                  'Showing EV chargers within ${radiusKm.toInt()} km of My Location',
            );
            onPreliminaryResult(prelimResult!);
          }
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
            'Showing EV chargers within ${radiusKm.toInt()} km of My Location',
      );
    }

    final res = await _fetchFromBackendOrOverpass(position, radiusKm);
    if (res.stations != null) {
      return EvChargingResult(
        stations: res.stations!,
        usedGps: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote:
            'Showing EV chargers within ${radiusKm.toInt()} km of My Location',
      );
    }

    return EvChargingResult(
      stations: const [],
      usedGps: true,
      hasError: true,
      locationStatus: GarageLocationStatus.ready,
      locationNote: res.error ?? 'Could not load nearby EV charging stations.',
    );
  }

  Future<Position?> getCurrentGpsPosition() async {
    final loc = await _resolveLocation();
    return loc.fresh ?? loc.lastKnown;
  }

  Future<({bool success, EvChargingStation? station, String? error})>
      submitStation({
    required String name,
    String? mapsUrl,
    double? latitude,
    double? longitude,
    required String chargerType,
  }) async {
    String connectorTypes = 'Type 2 AC';
    String powerKw = '10 kW';
    String vehicleTypes = '2-Wheeler, 4-Wheeler';
    if (chargerType == 'Fast DC') {
      connectorTypes = 'CCS2, CHAdeMO, Fast DC';
      powerKw = '50 kW';
      vehicleTypes = '4-Wheeler';
    } else if (chargerType == '2-Wheeler') {
      connectorTypes = '3.3 kW AC / Smart Plug';
      powerKw = '3.3 kW';
      vehicleTypes = '2-Wheeler, 3-Wheeler';
    }

    try {
      final resp = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/ev-stations'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'name': name.trim(),
              if (mapsUrl != null && mapsUrl.trim().isNotEmpty)
                'maps_url': mapsUrl.trim(),
              if (latitude != null && longitude != null) ...{
                'latitude': latitude,
                'longitude': longitude,
              },
              'operator': 'Community',
              'connector_types': connectorTypes,
              'power_kw': powerKw,
              'vehicle_types': vehicleTypes,
            }),
          )
          .timeout(const Duration(seconds: 20));

      final decoded = jsonDecode(resp.body);
      if (resp.statusCode == 201 &&
          decoded is Map<String, dynamic> &&
          decoded['success'] == true) {
        final rawStation = decoded['station'];
        final station = rawStation is Map
            ? EvChargingStation.fromMap(Map<String, dynamic>.from(rawStation))
            : null;
        return (success: true, station: station, error: null);
      }
      final msg = decoded is Map ? decoded['message']?.toString() : null;
      return (
        success: false,
        station: null,
        error: msg ?? 'Failed to save charger (HTTP ${resp.statusCode})',
      );
    } catch (e) {
      return (
        success: false,
        station: null,
        error: 'Could not save charger: $e',
      );
    }
  }

  Future<bool> openDirections(EvChargingStation station) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${station.latitude},${station.longitude}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
