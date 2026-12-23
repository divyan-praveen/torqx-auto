import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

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

  Future<List<GarageVehicle>> getVehicles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => GarageVehicle.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveList(List<GarageVehicle> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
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
    updated.add(vehicle.copyWith(isDefault: makeDefault));
    await _saveList(updated);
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
    }
    return list;
  }

  Future<List<GarageVehicle>> removeVehicle(String id) async {
    final list = List<GarageVehicle>.from(await getVehicles());
    list.removeWhere((v) => v.id == id);
    if (list.isNotEmpty && !list.any((v) => v.isDefault)) {
      list[0] = list[0].copyWith(isDefault: true);
    }
    await _saveList(list);
    return list;
  }

  Future<List<GarageVehicle>> setDefaultVehicle(String id) async {
    final list = await getVehicles();
    final updated =
        list.map((v) => v.copyWith(isDefault: v.id == id)).toList();
    await _saveList(updated);
    return updated;
  }
}
