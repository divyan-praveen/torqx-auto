import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteService {
  RouteService._();
  static final RouteService instance = RouteService._();

  final Map<String, List<LatLng>> _routeCache = {};

  String _cacheKey(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) {
    return '${startLat.toStringAsFixed(4)},${startLng.toStringAsFixed(4)}->${endLat.toStringAsFixed(4)},${endLng.toStringAsFixed(4)}';
  }

  Future<List<LatLng>> fetchDrivingRoute(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) async {
    final key = _cacheKey(startLat, startLng, endLat, endLng);
    final cached = _routeCache[key];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final fallback = [
      LatLng(startLat, startLng),
      LatLng(endLat, endLng),
    ];

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$startLng,$startLat;$endLng,$endLat?overview=full&geometries=geojson',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final routes = decoded['routes'];
          if (routes is List && routes.isNotEmpty) {
            final first = routes.first;
            if (first is Map && first['geometry'] is Map) {
              final coords = (first['geometry'] as Map)['coordinates'];
              if (coords is List && coords.isNotEmpty) {
                final points = <LatLng>[];
                for (final c in coords) {
                  if (c is List && c.length >= 2) {
                    final lng = (c[0] as num?)?.toDouble();
                    final lat = (c[1] as num?)?.toDouble();
                    if (lat != null &&
                        lng != null &&
                        lat.isFinite &&
                        lng.isFinite) {
                      points.add(LatLng(lat, lng));
                    }
                  }
                }
                if (points.length >= 2) {
                  _routeCache[key] = points;
                  return points;
                }
              }
            }
          }
        }
      }
    } catch (_) {
      // Fall back to straight-line endpoints if OSRM is unreachable
    }

    return fallback;
  }
}
