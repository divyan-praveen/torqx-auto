import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'auth_service.dart';

class SavedPlace {
  final String id;
  final String label;
  final String icon; // 'home' | 'work' | 'star'
  final String address;
  final double lat;
  final double lng;
  final String state;

  const SavedPlace({
    required this.id,
    required this.label,
    required this.icon,
    required this.address,
    required this.lat,
    required this.lng,
    this.state = '',
  });

  factory SavedPlace.fromJson(Map<String, dynamic> json) {
    return SavedPlace(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      icon: (json['icon'] ?? 'star').toString(),
      address: (json['address'] ?? '').toString(),
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      state: (json['state'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'icon': icon,
        'address': address,
        'lat': lat,
        'lng': lng,
        'state': state,
      };
}

class SavedPlacesService {
  SavedPlacesService._();
  static final SavedPlacesService instance = SavedPlacesService._();

  static const String storageKey = 'trip_planner_favourite_places';
  final ValueNotifier<int> placesVersion = ValueNotifier<int>(0);

  Future<List<SavedPlace>> getLocalPlaces() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => SavedPlace.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.label.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveLocalPlaces(List<SavedPlace> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
      placesVersion.value++;
    } catch (_) {}
  }

  Future<List<SavedPlace>> syncFromCloud() async {
    final local = await getLocalPlaces();
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return local;

    try {
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/user/saved-places'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final rawList = (body['places'] as List?) ?? const [];
        final cloudPlaces = rawList
            .whereType<Map>()
            .map((e) => SavedPlace.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.id.isNotEmpty && p.label.trim().isNotEmpty)
            .toList();

        if (cloudPlaces.isNotEmpty) {
          await saveLocalPlaces(cloudPlaces);
          return cloudPlaces;
        }

        if (local.isNotEmpty) {
          await _pushPlacesToCloud(local);
        }
      }
    } catch (_) {}
    return local;
  }

  Future<void> upsertPlaceToCloud(SavedPlace place) async {
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return;
    try {
      await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/user/saved-places'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(place.toJson()),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<void> _pushPlacesToCloud(List<SavedPlace> places) async {
    if (places.isEmpty) return;
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return;
    try {
      await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/user/saved-places'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'places': places.map((e) => e.toJson()).toList(),
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {}
  }

  Future<void> deletePlaceFromCloud(String clientId) async {
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return;
    try {
      await http
          .delete(
            Uri.parse(
              '${ApiConfig.baseUrl}/user/saved-places/${Uri.encodeComponent(clientId)}',
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
