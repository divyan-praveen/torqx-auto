import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import 'garage_finder_service.dart';
import 'local_api_cache_service.dart';

class EvChargingStation {
  final String id;
  final String name;
  final String operatorName;
  final String address;
  final double latitude;
  final double longitude;
  final double? distanceKm;
  final String distanceType;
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
    this.distanceType = 'haversine',
    required this.connectorTypes,
    this.powerKw,
    this.powerKwDisplay,
    required this.vehicleTypes,
    this.is24x7 = false,
    this.isGovt = false,
    this.chargerCodes = '',
    this.source = 'manual',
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
      address: (map['address'] ?? '').toString().trim(),
      latitude: lat,
      longitude: lng,
      distanceKm: _parseDouble(map['distance_km']),
      distanceType: (map['distance_type'] ?? 'haversine').toString().trim(),
      connectorTypes: _parseStringList(map['connector_types']),
      powerKw: _parseDouble(map['power_kw']),
      powerKwDisplay: map['power_kw_display']?.toString(),
      vehicleTypes: _parseStringList(map['vehicle_types']),
      is24x7: map['is_24x7'] == true || map['is_24x7'] == 1,
      isGovt: map['is_govt'] == true || map['is_govt'] == 1,
      chargerCodes: (map['charger_codes'] ?? '').toString().trim(),
      source: (map['source'] ?? 'manual').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'operator': operatorName,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'distance_km': distanceKm,
        'distance_type': distanceType,
        'connector_types': connectorTypes,
        'power_kw': powerKw,
        'power_kw_display': powerKwDisplay,
        'vehicle_types': vehicleTypes,
        'is_24x7': is24x7,
        'is_govt': isGovt,
        'charger_codes': chargerCodes,
        'source': source,
      };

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

  int? get numericId =>
      int.tryParse(id.replaceFirst(RegExp(r'^db-', caseSensitive: false), ''));

  bool get supportsTwoWheeler {
    return vehicleTypes.any((v) => v.toLowerCase().contains('2-wheeler')) ||
        (powerKw != null && powerKw! <= 15);
  }
}

class EvConnectorDetail {
  final int displayId;
  final String connectorType;
  final bool availability;
  final String status;
  final String errorMessage;

  const EvConnectorDetail({
    required this.displayId,
    required this.connectorType,
    required this.availability,
    required this.status,
    this.errorMessage = '',
  });

  factory EvConnectorDetail.fromMap(Map<String, dynamic> map) {
    final avail = map['availability'] == true || map['availability'] == 1;
    return EvConnectorDetail(
      displayId: int.tryParse((map['display_id'] ?? '1').toString()) ?? 1,
      connectorType: (map['connector_type'] ?? 'CCS-2').toString(),
      availability: avail,
      status: (map['status'] ?? (avail ? 'available' : 'unavailable'))
          .toString()
          .toLowerCase(),
      errorMessage: (map['error_message'] ?? '').toString().trim(),
    );
  }
}

class EvChargerDetail {
  final String chargerName;
  final String type;
  final double? powerRating;
  final String? priceWithCurrency;
  final double? price;
  final List<EvConnectorDetail> connectors;

  const EvChargerDetail({
    required this.chargerName,
    required this.type,
    this.powerRating,
    this.priceWithCurrency,
    this.price,
    required this.connectors,
  });

  factory EvChargerDetail.fromMap(Map<String, dynamic> map) {
    final rawConns = map['connectors'];
    final conns = rawConns is List
        ? rawConns
            .whereType<Map>()
            .map((c) => EvConnectorDetail.fromMap(Map<String, dynamic>.from(c)))
            .toList()
        : const <EvConnectorDetail>[];
    return EvChargerDetail(
      chargerName: (map['charger_name'] ?? 'EV Charger').toString(),
      type: (map['type'] ?? 'DC').toString(),
      powerRating: EvChargingStation._parseDouble(map['power_rating']),
      priceWithCurrency: map['price_with_currency']?.toString(),
      price: EvChargingStation._parseDouble(map['price']),
      connectors: conns,
    );
  }
}

class EvStationDetail {
  final dynamic externalId;
  final String name;
  final String operatorName;
  final String address;
  final String isOpen;
  final String operationalTime;
  final double? rating;
  final int reviewCount;
  final String? bannerUrl;
  final List<EvChargerDetail> chargers;

  const EvStationDetail({
    this.externalId,
    required this.name,
    required this.operatorName,
    required this.address,
    required this.isOpen,
    required this.operationalTime,
    this.rating,
    this.reviewCount = 0,
    this.bannerUrl,
    required this.chargers,
  });

  factory EvStationDetail.fromMap(Map<String, dynamic> map) {
    final rawChargers = map['chargers'];
    final chargers = rawChargers is List
        ? rawChargers
            .whereType<Map>()
            .map((c) => EvChargerDetail.fromMap(Map<String, dynamic>.from(c)))
            .toList()
        : const <EvChargerDetail>[];
    return EvStationDetail(
      externalId: map['external_id'],
      name: (map['name'] ?? 'EV Charging Station').toString(),
      operatorName: (map['operator'] ?? 'Public Network').toString(),
      address: (map['address'] ?? '').toString(),
      isOpen: (map['is_open'] ?? 'Open Now').toString(),
      operationalTime: (map['operational_time'] ?? '24 hours').toString(),
      rating: EvChargingStation._parseDouble(map['rating']),
      reviewCount: int.tryParse((map['review_count'] ?? '0').toString()) ?? 0,
      bannerUrl: map['banner_url']?.toString(),
      chargers: chargers,
    );
  }
}

class EvChargingResult {
  final List<EvChargingStation> stations;
  final bool usedGps;
  final bool hasError;
  final GarageLocationStatus locationStatus;
  final String? locationNote;
  final double? userLat;
  final double? userLng;

  const EvChargingResult({
    required this.stations,
    required this.usedGps,
    this.hasError = false,
    this.locationStatus = GarageLocationStatus.unavailable,
    this.locationNote,
    this.userLat,
    this.userLng,
  });
}

class EvChargingService {
  EvChargingService._();
  static final EvChargingService instance = EvChargingService._();

  static const Duration _osrmCacheTtl = Duration(minutes: 5);
  static const Duration _regionCacheTtl = Duration(minutes: 15);
  final Map<String, ({DateTime expiresAt, Map<String, double> distancesKm})>
      _osrmDistanceCache = {};
  final Map<String, ({DateTime expiresAt, List<EvChargingStation> stations})>
      _regionCache = {};
  List<EvChargingStation> _lastSuccessfulStations = const [];

  String _regionCacheKey(double lat, double lng, double radiusKm) {
    final radiusBucket = (radiusKm / 5).ceil() * 5;
    return '${lat.toStringAsFixed(2)},${lng.toStringAsFixed(2)},$radiusBucket';
  }

  List<EvChargingStation>? _getCachedRegion(
    double lat,
    double lng,
    double radiusKm,
  ) {
    final key = _regionCacheKey(lat, lng, radiusKm);
    final entry = _regionCache[key];
    if (entry != null && entry.expiresAt.isAfter(DateTime.now())) {
      return entry.stations;
    }
    return null;
  }

  void _saveCachedRegion(
    double lat,
    double lng,
    double radiusKm,
    List<EvChargingStation> stations,
  ) {
    final key = _regionCacheKey(lat, lng, radiusKm);
    _regionCache[key] = (
      expiresAt: DateTime.now().add(_regionCacheTtl),
      stations: stations,
    );
    if (stations.isNotEmpty) {
      _lastSuccessfulStations = stations;
      LocalApiCacheService.instance.putCached(
        'ev_nearby',
        jsonEncode(stations.map((s) => s.toMap()).toList()),
      );
    }
  }

  Future<EvChargingResult?> getCachedNearbyStations() async {
    try {
      final raw = await LocalApiCacheService.instance.getCached('ev_nearby');
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final stations = decoded
          .whereType<Map>()
          .map((e) => EvChargingStation.fromMap(Map<String, dynamic>.from(e)))
          .where((s) => s.latitude != 0 && s.longitude != 0)
          .toList();
      if (stations.isEmpty) return null;

      Position? pos;
      try {
        pos = await Geolocator.getLastKnownPosition()
            .timeout(const Duration(seconds: 2));
      } catch (_) {}

      final List<EvChargingStation> sorted = pos == null
          ? stations
          : (stations.map((s) {
              final km = Geolocator.distanceBetween(
                    pos!.latitude,
                    pos.longitude,
                    s.latitude,
                    s.longitude,
                  ) /
                  1000.0;
              return EvChargingStation(
                id: s.id,
                name: s.name,
                operatorName: s.operatorName,
                address: s.address,
                latitude: s.latitude,
                longitude: s.longitude,
                distanceKm: km,
                distanceType: 'haversine',
                connectorTypes: s.connectorTypes,
                powerKw: s.powerKw,
                powerKwDisplay: s.powerKwDisplay,
                vehicleTypes: s.vehicleTypes,
                is24x7: s.is24x7,
                isGovt: s.isGovt,
                chargerCodes: s.chargerCodes,
                source: s.source,
              );
            }).toList()
              ..sort(
                (a, b) => (a.distanceKm ?? 9999).compareTo(b.distanceKm ?? 9999),
              ));

      return EvChargingResult(
        stations: sorted,
        usedGps: pos != null,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'Showing saved stations...',
        userLat: pos?.latitude ?? stations.first.latitude,
        userLng: pos?.longitude ?? stations.first.longitude,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<EvChargingStation>?> _fetchFromOverpassFallback(
    double lat,
    double lng,
    double radiusKm,
    Position distanceOrigin,
  ) async {
    final meters = (radiusKm.clamp(5.0, 50.0) * 1000).round();
    final query =
        '[out:json][timeout:12];node["amenity"="charging_station"](around:$meters,$lat,$lng);out body;';
    const mirrors = [
      'https://overpass.kumi.systems/api/interpreter',
      'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
    ];

    for (final mirror in mirrors) {
      try {
        final resp = await http
            .post(
              Uri.parse(mirror),
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded',
              },
              body: {'data': query},
            )
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200) continue;

        final decoded = jsonDecode(resp.body);
        final elements =
            decoded is Map<String, dynamic> ? decoded['elements'] : null;
        if (elements is! List) continue;

        final stations = <EvChargingStation>[];
        for (final el in elements) {
          if (el is! Map) continue;
          final elLat = EvChargingStation._parseDouble(el['lat']);
          final elLng = EvChargingStation._parseDouble(el['lon']);
          if (elLat == null || elLng == null) continue;
          final tags = el['tags'] is Map
              ? Map<String, dynamic>.from(el['tags'] as Map)
              : const <String, dynamic>{};
          final name = (tags['name'] ?? tags['operator'] ?? 'Public EV Charger')
              .toString()
              .trim();
          final operatorName =
              (tags['operator'] ?? tags['network'] ?? 'Public Network')
                  .toString()
                  .trim();
          final addressParts = [
            tags['addr:street'],
            tags['addr:city'],
          ].where((p) => p != null && p.toString().trim().isNotEmpty).toList();
          final connectors = <String>[];
          if (tags.containsKey('socket:type2') ||
              tags.containsKey('socket:type2_combo')) {
            if (tags.containsKey('socket:type2_combo')) {
              connectors.add('CCS2');
            }
            if (tags.containsKey('socket:type2')) {
              connectors.add('Type 2 AC');
            }
          }
          if (tags.containsKey('socket:chademo')) connectors.add('CHAdeMO');
          if (connectors.isEmpty) connectors.add('Type 2 AC');

          stations.add(
            EvChargingStation(
              id: 'osm-${el['id'] ?? '${elLat}_$elLng'}',
              name: name.isEmpty ? 'Public EV Charger' : name,
              operatorName: operatorName,
              address: addressParts.join(', '),
              latitude: elLat,
              longitude: elLng,
              connectorTypes: connectors,
              powerKw: EvChargingStation._parseDouble(tags['maxpower']),
              vehicleTypes: const ['2-Wheeler', '4-Wheeler'],
              is24x7: tags['opening_hours']?.toString() == '24/7',
              source: 'overpass',
            ),
          );
        }

        return _recalculateDistances(stations, distanceOrigin);
      } catch (_) {
        // Try next mirror
      }
    }
    return null;
  }

  String _stationCacheKey(EvChargingStation s) =>
      s.id.isNotEmpty ? s.id : '${s.latitude}_${s.longitude}';

  EvChargingStation _withDistance(
    EvChargingStation s,
    double distanceKm, {
    String? distanceType,
  }) {
    return EvChargingStation(
      id: s.id,
      name: s.name,
      operatorName: s.operatorName,
      address: s.address,
      latitude: s.latitude,
      longitude: s.longitude,
      distanceKm: distanceKm,
      distanceType: distanceType ?? s.distanceType,
      connectorTypes: s.connectorTypes,
      powerKw: s.powerKw,
      powerKwDisplay: s.powerKwDisplay,
      vehicleTypes: s.vehicleTypes,
      is24x7: s.is24x7,
      isGovt: s.isGovt,
      chargerCodes: s.chargerCodes,
      source: s.source,
    );
  }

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

  List<EvChargingStation> _recalculateDistances(
    List<EvChargingStation> stations,
    Position pos,
  ) {
    final updated = stations.map((s) {
      if (s.distanceType == 'road' && s.distanceKm != null) {
        return s;
      }
      final meters = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        s.latitude,
        s.longitude,
      );
      return _withDistance(s, meters / 1000.0, distanceType: 'haversine');
    }).toList();

    updated.sort(
      (a, b) => (a.distanceKm ?? 99999).compareTo(b.distanceKm ?? 99999),
    );
    return updated;
  }

  Future<List<EvChargingStation>> _applyOsrmRoadDistances(
    List<EvChargingStation> stations,
    Position pos,
  ) async {
    if (stations.isEmpty) return stations;

    final topCount = stations.length > 40 ? 40 : stations.length;
    final top = stations.sublist(0, topCount);

    // Preserve backend OSRM road distances without redundant client OSRM calls.
    if (top.every((s) => s.distanceType == 'road' && s.distanceKm != null)) {
      return stations;
    }

    final gpsKey =
        '${pos.latitude.toStringAsFixed(3)},${pos.longitude.toStringAsFixed(3)}';

    Map<String, double>? roadMap;
    final cached = _osrmDistanceCache[gpsKey];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      final allCached =
          top.every((s) => cached.distancesKm.containsKey(_stationCacheKey(s)));
      if (allCached) {
        roadMap = cached.distancesKm;
      }
    }

    if (roadMap == null) {
      final map = <String, double>{};
      const batchSize = 30;
      final futures = <Future<void>>[];

      for (var start = 0; start < top.length; start += batchSize) {
        final end =
            (start + batchSize) > top.length ? top.length : (start + batchSize);
        final slice = top.sublist(start, end);
        futures.add(() async {
          try {
            final destCoords =
                slice.map((s) => '${s.longitude},${s.latitude}').join(';');
            final uri = Uri.parse(
              'https://router.project-osrm.org/table/v1/driving/${pos.longitude},${pos.latitude};$destCoords?sources=0&annotations=distance',
            );
            final resp =
                await http.get(uri).timeout(const Duration(seconds: 4));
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
                      map[_stationCacheKey(slice[i])] =
                          double.parse((val.toDouble() / 1000.0).toStringAsFixed(1));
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
      if (map.isNotEmpty) {
        roadMap = map;
        _osrmDistanceCache[gpsKey] = (
          expiresAt: DateTime.now().add(_osrmCacheTtl),
          distancesKm: map,
        );
      }
    }

    if (roadMap == null || roadMap.isEmpty) {
      return stations;
    }

    final updated = stations.map((s) {
      final roadKm = roadMap![_stationCacheKey(s)];
      return roadKm != null
          ? _withDistance(s, roadKm, distanceType: 'road')
          : s;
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

  Future<({List<EvChargingStation>? stations, String? error})>
      _fetchFromBackend(Position pos, double radiusKm) async {
    final cached = _getCachedRegion(pos.latitude, pos.longitude, radiusKm);
    if (cached != null) {
      return (stations: _recalculateDistances(cached, pos), error: null);
    }

    try {
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/ev-stations/nearby?lat=${pos.latitude}&lng=${pos.longitude}&radius=$radiusKm',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final parsed = _parsePayload(resp.body, pos);
        final withRoadDistances = await _applyOsrmRoadDistances(parsed, pos);
        _saveCachedRegion(
          pos.latitude,
          pos.longitude,
          radiusKm,
          withRoadDistances,
        );
        return (stations: withRoadDistances, error: null);
      }
      if (resp.statusCode == 429) {
        final fallback = await _fetchFromOverpassFallback(
          pos.latitude,
          pos.longitude,
          radiusKm,
          pos,
        );
        if (fallback != null && fallback.isNotEmpty) {
          _saveCachedRegion(pos.latitude, pos.longitude, radiusKm, fallback);
          return (stations: fallback, error: null);
        }
        if (_lastSuccessfulStations.isNotEmpty) {
          return (
            stations: _recalculateDistances(_lastSuccessfulStations, pos),
            error: null,
          );
        }
      }
      return (stations: null, error: 'Backend returned HTTP ${resp.statusCode}');
    } catch (e) {
      return (stations: null, error: 'Backend error: $e');
    }
  }

  Future<EvChargingResult> fetchStationsForMapRegion({
    required double centerLat,
    required double centerLng,
    required double radiusKm,
    double? userGpsLat,
    double? userGpsLng,
  }) async {
    final originLat = userGpsLat ?? centerLat;
    final originLng = userGpsLng ?? centerLng;
    final centerPos = Position(
      latitude: centerLat,
      longitude: centerLng,
      timestamp: DateTime.now(),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    final originPos = userGpsLat != null && userGpsLng != null
        ? Position(
            latitude: originLat,
            longitude: originLng,
            timestamp: DateTime.now(),
            accuracy: 10,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          )
        : centerPos;

    final cached = _getCachedRegion(centerLat, centerLng, radiusKm);
    if (cached != null) {
      return EvChargingResult(
        stations: _recalculateDistances(cached, originPos),
        usedGps: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'EV chargers in map area',
        userLat: originLat,
        userLng: originLng,
      );
    }

    try {
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/ev-stations/nearby?lat=$centerLat&lng=$centerLng&radius=$radiusKm',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final raw = decoded is Map<String, dynamic> ? decoded['stations'] : null;
        final list = raw is List
            ? raw
                .whereType<Map>()
                .map((m) => EvChargingStation.fromMap(Map<String, dynamic>.from(m)))
                .toList()
            : <EvChargingStation>[];

        final recalc = list.map((s) {
          if (userGpsLat == null &&
              s.distanceType == 'road' &&
              s.distanceKm != null) {
            return s;
          }
          final meters = Geolocator.distanceBetween(
            originPos.latitude,
            originPos.longitude,
            s.latitude,
            s.longitude,
          );
          return _withDistance(s, meters / 1000.0, distanceType: 'haversine');
        }).toList()
          ..sort(
            (a, b) => (a.distanceKm ?? 99999).compareTo(b.distanceKm ?? 99999),
          );

        final withRoad = await _applyOsrmRoadDistances(recalc, originPos);
        _saveCachedRegion(centerLat, centerLng, radiusKm, withRoad);
        return EvChargingResult(
          stations: withRoad,
          usedGps: true,
          locationStatus: GarageLocationStatus.ready,
          locationNote: 'EV chargers in map area',
          userLat: originLat,
          userLng: originLng,
        );
      }

      if (resp.statusCode == 429) {
        final fallback = await _fetchFromOverpassFallback(
          centerLat,
          centerLng,
          radiusKm,
          originPos,
        );
        if (fallback != null && fallback.isNotEmpty) {
          _saveCachedRegion(centerLat, centerLng, radiusKm, fallback);
          return EvChargingResult(
            stations: fallback,
            usedGps: true,
            locationStatus: GarageLocationStatus.ready,
            locationNote: 'EV chargers in map area',
            userLat: originLat,
            userLng: originLng,
          );
        }
        if (_lastSuccessfulStations.isNotEmpty) {
          return EvChargingResult(
            stations: _recalculateDistances(_lastSuccessfulStations, originPos),
            usedGps: true,
            locationStatus: GarageLocationStatus.ready,
            locationNote: 'Showing cached EV chargers',
            userLat: originLat,
            userLng: originLng,
          );
        }
      }

      return EvChargingResult(
        stations: const [],
        usedGps: true,
        hasError: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'Backend returned HTTP ${resp.statusCode}',
        userLat: originLat,
        userLng: originLng,
      );
    } catch (e) {
      return EvChargingResult(
        stations: const [],
        usedGps: true,
        hasError: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote: 'Backend error: $e',
        userLat: originLat,
        userLng: originLng,
      );
    }
  }

  Future<EvChargingResult> findNearbyStations({
    double radiusKm = 25,
    double? customLat,
    double? customLng,
    String? customLabel,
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
      final res = await _fetchFromBackend(customPos, radiusKm);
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
          userLat: customLat,
          userLng: customLng,
        );
      }
      return EvChargingResult(
        stations: const [],
        usedGps: true,
        hasError: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote:
            res.error ?? 'Could not load nearby EV charging stations.',
        userLat: customLat,
        userLng: customLng,
      );
    }

    final loc = await _resolveLocation();
    final position = loc.fresh ?? loc.lastKnown;
    if (position == null) {
      return EvChargingResult(
        stations: const [],
        usedGps: false,
        locationStatus: loc.status,
      );
    }

    final res = await _fetchFromBackend(position, radiusKm);
    if (res.stations != null) {
      return EvChargingResult(
        stations: res.stations!,
        usedGps: true,
        locationStatus: GarageLocationStatus.ready,
        locationNote:
            'Showing EV chargers within ${radiusKm.toInt()} km of My GPS Location',
        userLat: position.latitude,
        userLng: position.longitude,
      );
    }

    return EvChargingResult(
      stations: const [],
      usedGps: true,
      hasError: true,
      locationStatus: GarageLocationStatus.ready,
      locationNote: res.error ?? 'Could not load nearby EV charging stations.',
      userLat: position.latitude,
      userLng: position.longitude,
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

  Future<EvStationDetail> fetchStationDetails(int stationId) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/ev-stations/$stationId/details');
    final resp = await http.get(uri).timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic> && decoded['success'] == true) {
        return EvStationDetail.fromMap(decoded);
      }
    }
    throw Exception('Failed to load station details (HTTP ${resp.statusCode})');
  }

  Future<bool> openDirections(EvChargingStation station) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${station.latitude},${station.longitude}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
