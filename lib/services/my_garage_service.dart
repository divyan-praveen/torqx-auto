import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../config/api_config.dart';
import 'auth_service.dart';

class GarageVehicle {
  final String id;
  final int? catalogModelId;
  final String brand;
  final String modelName;
  final String? variantName;
  final String vehicleCategory; // 'car' or 'bike'
  final String fuelType; // 'Petrol', 'Diesel', 'CNG', 'Hybrid', 'Electric'
  final double? customMileage; // km/L, km/kg, or km/kWh
  final String? cardImageUrl;
  final String? nickname;
  final bool isDefault;

  const GarageVehicle({
    required this.id,
    this.catalogModelId,
    required this.brand,
    required this.modelName,
    this.variantName,
    required this.vehicleCategory,
    required this.fuelType,
    this.customMileage,
    this.cardImageUrl,
    this.nickname,
    this.isDefault = false,
  });

  String get displayTitle => '$brand $modelName';

  String get efficiencyUnit =>
      fuelType == 'Electric' ? 'km/kWh' : (fuelType == 'CNG' ? 'km/kg' : 'km/L');

  GarageVehicle copyWith({
    String? id,
    int? catalogModelId,
    bool clearCatalogModelId = false,
    String? brand,
    String? modelName,
    String? variantName,
    String? vehicleCategory,
    String? fuelType,
    double? customMileage,
    String? cardImageUrl,
    bool clearCardImageUrl = false,
    String? nickname,
    bool? isDefault,
  }) {
    return GarageVehicle(
      id: id ?? this.id,
      catalogModelId:
          clearCatalogModelId ? null : (catalogModelId ?? this.catalogModelId),
      brand: brand ?? this.brand,
      modelName: modelName ?? this.modelName,
      variantName: variantName ?? this.variantName,
      vehicleCategory: vehicleCategory ?? this.vehicleCategory,
      fuelType: fuelType ?? this.fuelType,
      customMileage: customMileage ?? this.customMileage,
      cardImageUrl:
          clearCardImageUrl ? null : (cardImageUrl ?? this.cardImageUrl),
      nickname: nickname ?? this.nickname,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  factory GarageVehicle.fromJson(Map<String, dynamic> json) {
    return GarageVehicle(
      id: (json['id'] ?? '').toString(),
      catalogModelId: (json['catalogModelId'] as num?)?.toInt(),
      brand: (json['brand'] ?? '').toString(),
      modelName: (json['modelName'] ?? '').toString(),
      variantName: json['variantName']?.toString(),
      vehicleCategory: (json['vehicleCategory'] ?? 'car').toString(),
      fuelType: (json['fuelType'] ?? 'Petrol').toString(),
      customMileage: (json['customMileage'] as num?)?.toDouble(),
      cardImageUrl: json['cardImageUrl']?.toString(),
      nickname: json['nickname']?.toString(),
      isDefault: json['isDefault'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'catalogModelId': catalogModelId,
        'brand': brand,
        'modelName': modelName,
        'variantName': variantName,
        'vehicleCategory': vehicleCategory,
        'fuelType': fuelType,
        'customMileage': customMileage,
        'cardImageUrl': cardImageUrl,
        'nickname': nickname,
        'isDefault': isDefault,
      };
}

class MyGarageService {
  MyGarageService._();
  static final MyGarageService instance = MyGarageService._();

  static const _storageKey = 'my_garage_vehicles';
  static const _sqliteDbName = 'torqx_garage.db';
  static const _sqliteTable = 'garage_vehicles';

  final ValueNotifier<int> vehiclesVersion = ValueNotifier<int>(0);
  Database? _db;

  Future<Database?> _getDb() async {
    if (kIsWeb) return null;
    if (_db != null && _db!.isOpen) return _db;
    final dbDir = await getDatabasesPath();
    final dbPath = '$dbDir/$_sqliteDbName';
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS $_sqliteTable (
            id TEXT PRIMARY KEY,
            catalogModelId INTEGER,
            brand TEXT NOT NULL,
            modelName TEXT NOT NULL,
            variantName TEXT,
            vehicleCategory TEXT NOT NULL,
            fuelType TEXT NOT NULL,
            customMileage REAL,
            cardImageUrl TEXT,
            nickname TEXT,
            isDefault INTEGER NOT NULL DEFAULT 0
          );
        ''');
      },
    );
    return _db;
  }

  Future<void> _syncToSqlite(List<GarageVehicle> list) async {
    if (kIsWeb) return;
    try {
      final db = await _getDb();
      if (db == null) return;
      await db.transaction((txn) async {
        await txn.delete(_sqliteTable);
        for (final v in list) {
          await txn.insert(
            _sqliteTable,
            {
              'id': v.id,
              'catalogModelId': v.catalogModelId,
              'brand': v.brand,
              'modelName': v.modelName,
              'variantName': v.variantName,
              'vehicleCategory': v.vehicleCategory,
              'fuelType': v.fuelType,
              'customMileage': v.customMileage,
              'cardImageUrl': v.cardImageUrl,
              'nickname': v.nickname,
              'isDefault': v.isDefault ? 1 : 0,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });
    } catch (_) {}
  }

  Future<List<GarageVehicle>> getVehicles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List;
        final list = decoded
            .whereType<Map>()
            .map((e) => GarageVehicle.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        await _syncToSqlite(list);
        return list;
      } catch (e) {
        debugPrint('[MY_GARAGE] Failed parsing local SharedPreferences: $e');
      }
    }

    if (!kIsWeb) {
      try {
        final db = await _getDb();
        if (db != null) {
          final rows = await db.query(_sqliteTable);
          if (rows.isNotEmpty) {
            final sqliteList = rows.map((row) {
              return GarageVehicle(
                id: (row['id'] ?? '').toString(),
                catalogModelId: (row['catalogModelId'] as num?)?.toInt(),
                brand: (row['brand'] ?? '').toString(),
                modelName: (row['modelName'] ?? '').toString(),
                variantName: row['variantName']?.toString(),
                vehicleCategory: (row['vehicleCategory'] ?? 'car').toString(),
                fuelType: (row['fuelType'] ?? 'Petrol').toString(),
                customMileage: (row['customMileage'] as num?)?.toDouble(),
                cardImageUrl: row['cardImageUrl']?.toString(),
                nickname: row['nickname']?.toString(),
                isDefault: (row['isDefault'] as num?)?.toInt() == 1,
              );
            }).toList();
            try {
              await prefs.setString(
                _storageKey,
                jsonEncode(sqliteList.map((e) => e.toJson()).toList()),
              );
            } catch (_) {}
            return sqliteList;
          }
        }
      } catch (e) {
        debugPrint('[MY_GARAGE] SQLite load error: $e');
      }
    }
    return const [];
  }

  Future<void> _saveList(List<GarageVehicle> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    await _syncToSqlite(list);
    vehiclesVersion.value++;
  }

  Future<List<GarageVehicle>> syncFromCloud() async {
    final local = await getVehicles();
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) {
      debugPrint('[MY_GARAGE] syncFromCloud skipped: user not signed in');
      return local;
    }

    try {
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/user/garage'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final rawList = (body['vehicles'] as List?) ?? const [];
        final cloudVehicles = rawList
            .whereType<Map>()
            .map((e) => GarageVehicle.fromJson(Map<String, dynamic>.from(e)))
            .where((v) => v.id.isNotEmpty && v.brand.isNotEmpty)
            .toList();

        if (cloudVehicles.isNotEmpty) {
          await _saveList(cloudVehicles);
          return cloudVehicles;
        }

        if (local.isNotEmpty) {
          await _pushVehiclesToCloud(local);
        }
      } else {
        debugPrint(
          '[MY_GARAGE] GET /user/garage failed (${res.statusCode}): ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('[MY_GARAGE] syncFromCloud error: $e');
    }
    return local;
  }

  Future<void> _pushVehicleToCloud(GarageVehicle vehicle) async {
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) {
      debugPrint('[MY_GARAGE] _pushVehicleToCloud skipped: user not signed in');
      return;
    }
    try {
      final res = await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/user/garage'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(vehicle.toJson()),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200 && res.statusCode != 201) {
        debugPrint(
          '[MY_GARAGE] PUT /user/garage failed (${res.statusCode}): ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('[MY_GARAGE] _pushVehicleToCloud error: $e');
    }
  }

  Future<void> _pushVehiclesToCloud(List<GarageVehicle> vehicles) async {
    if (vehicles.isEmpty) return;
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return;
    try {
      final res = await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/user/garage'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'vehicles': vehicles.map((e) => e.toJson()).toList(),
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200 && res.statusCode != 201) {
        debugPrint(
          '[MY_GARAGE] Batch PUT /user/garage failed (${res.statusCode}): ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('[MY_GARAGE] _pushVehiclesToCloud error: $e');
    }
  }

  Future<void> _deleteVehicleFromCloud(String clientId) async {
    final token = await AuthService.instance.getToken();
    if (token == null || token.isEmpty) return;
    try {
      final res = await http
          .delete(
            Uri.parse(
              '${ApiConfig.baseUrl}/user/garage/${Uri.encodeComponent(clientId)}',
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        debugPrint(
          '[MY_GARAGE] DELETE /user/garage/$clientId failed (${res.statusCode}): ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('[MY_GARAGE] _deleteVehicleFromCloud error: $e');
    }
  }

  static bool isInvalidLogoImageUrl(String? url) {
    if (url == null) return false;
    final lower = url.trim().toLowerCase();
    if (lower.isEmpty) return false;
    return lower.contains('logo') ||
        lower.contains('wordmark') ||
        lower.contains('icon') ||
        lower.contains('emblem') ||
        lower.contains('flag') ||
        lower.contains('hero_motocorp') ||
        lower.endsWith('.svg') ||
        lower.contains('.svg?');
  }

  /// Queries Wikipedia PageImages API (free, no key) for a vehicle thumbnail
  /// URL when the local catalog DB has no photo for that make/model.
  Future<String?> fetchWikipediaThumbnailUrl({
    required String make,
    required String model,
    bool isTwoWheeler = false,
    bool isElectric = false,
  }) async {
    final baseQuery = '$make $model'.trim();
    if (baseQuery.isEmpty) return null;

    final suffix = isTwoWheeler
        ? (isElectric ? 'electric scooter' : 'motorcycle')
        : 'car';
    final queries = <String>[
      '$baseQuery $suffix',
      baseQuery,
    ];

    final keywords = '$make $model'
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();

    for (final query in queries) {
      try {
        final uri = Uri.parse(
          'https://en.wikipedia.org/w/api.php'
          '?action=query'
          '&generator=search'
          '&gsrsearch=${Uri.encodeQueryComponent(query)}'
          '&gsrlimit=3'
          '&prop=pageimages'
          '&pithumbsize=500'
          '&format=json'
          '&origin=*',
        );
        final res = await http
            .get(uri, headers: const {'User-Agent': 'TorqXAuto/1.0'})
            .timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        if (decoded is! Map<String, dynamic>) continue;
        final queryObj = decoded['query'];
        if (queryObj is! Map) continue;
        final pages = queryObj['pages'];
        if (pages is! Map || pages.isEmpty) continue;

        final sortedPages = pages.values.whereType<Map>().toList()
          ..sort((a, b) {
            final idxA = (a['index'] as num?)?.toInt() ?? 999;
            final idxB = (b['index'] as num?)?.toInt() ?? 999;
            return idxA.compareTo(idxB);
          });

        for (final page in sortedPages) {
          final title = (page['title'] ?? '').toString().toLowerCase();
          final titleMatchesModel = keywords.isEmpty ||
              keywords.any((kw) => title.contains(kw));
          if (!titleMatchesModel) continue;

          final thumb = page['thumbnail'];
          if (thumb is! Map) continue;
          final source = (thumb['source'] ?? '').toString().trim();
          final parsed = Uri.tryParse(source);
          if (source.isNotEmpty &&
              parsed != null &&
              (parsed.scheme == 'https' || parsed.scheme == 'http') &&
              !isInvalidLogoImageUrl(source)) {
            return source;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<GarageVehicle?> getDefaultVehicle() async {
    final list = await getVehicles();
    if (list.isEmpty) return null;
    return list.firstWhere((v) => v.isDefault, orElse: () => list.first);
  }

  Future<List<GarageVehicle>> addVehicle(GarageVehicle vehicle) async {
    final list = List<GarageVehicle>.from(await getVehicles());
    final makeDefault = list.isEmpty || vehicle.isDefault;
    final updated = makeDefault
        ? list.map((v) => v.copyWith(isDefault: false)).toList()
        : list;
    final saved = vehicle.copyWith(isDefault: makeDefault);
    updated.add(saved);
    await _saveList(updated);
    await _pushVehicleToCloud(saved);
    return updated;
  }

  Future<List<GarageVehicle>> updateVehicle(GarageVehicle vehicle) async {
    final list = List<GarageVehicle>.from(await getVehicles());
    final idx = list.indexWhere((v) => v.id == vehicle.id);
    if (idx >= 0) {
      if (vehicle.isDefault) {
        for (int i = 0; i < list.length; i++) {
          list[i] = list[i].copyWith(isDefault: false);
        }
      }
      list[idx] = vehicle;
      await _saveList(list);
      await _pushVehicleToCloud(vehicle);
    }
    return list;
  }

  Future<List<GarageVehicle>> removeVehicle(String id) async {
    final list = List<GarageVehicle>.from(await getVehicles());
    list.removeWhere((v) => v.id == id);
    GarageVehicle? promoted;
    if (list.isNotEmpty && !list.any((v) => v.isDefault)) {
      promoted = list[0].copyWith(isDefault: true);
      list[0] = promoted;
    }
    await _saveList(list);
    unawaited(_deleteVehicleFromCloud(id));
    if (promoted != null) {
      unawaited(_pushVehicleToCloud(promoted));
    }
    return list;
  }

  Future<List<GarageVehicle>> setDefaultVehicle(String id) async {
    final list = await getVehicles();
    final updated =
        list.map((v) => v.copyWith(isDefault: v.id == id)).toList();
    await _saveList(updated);
    unawaited(_pushVehiclesToCloud(updated));
    return updated;
  }
}
