import 'dart:convert';

import '../utils/price_formatter.dart';

String normalizeDisplayFuel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'Petrol';
  final lower = trimmed.toLowerCase();
  if (lower.contains('kwh')) return 'Electric';
  if (lower.endsWith('electric + pet') ||
      lower.endsWith('electric + petr') ||
      lower.endsWith('electric + petro')) {
    return 'Plug-in Hybrid (Electric + Petrol)';
  }
  if (lower.endsWith('electric + die') ||
      lower.endsWith('electric + dies')) {
    return 'Plug-in Hybrid (Electric + Diesel)';
  }
  return trimmed;
}

class CatalogModel {
  final int id;
  final String vehicleCategory;
  final String brand;
  final String modelName;
  final String slug;
  final String? bodyType;
  final int seatingCapacity;
  final double startingPriceLakh;
  final double? maxPriceLakh;
  final String launchStatus;
  final bool isPopular;
  final int popularityRank;
  final List<String> fuelTypes;
  final String? bestMileageDisplay;
  final String? engineSummary;
  final String? powerTorque;
  final int? bootSpaceLitres;
  final String? warrantySummary;
  final String? quickSummary;
  final String? faceliftNotes;
  final List<String> standardFeatures;
  final List<Map<String, dynamic>> colorOptions;
  final List<Map<String, dynamic>> galleryImages;
  final String cardImageUrl;
  final bool isDiscontinued;
  final String? productionYears;

  const CatalogModel({
    required this.id,
    required this.vehicleCategory,
    required this.brand,
    required this.modelName,
    required this.slug,
    this.bodyType,
    required this.seatingCapacity,
    required this.startingPriceLakh,
    this.maxPriceLakh,
    required this.launchStatus,
    required this.isPopular,
    required this.popularityRank,
    required this.fuelTypes,
    this.bestMileageDisplay,
    this.engineSummary,
    this.powerTorque,
    this.bootSpaceLitres,
    this.warrantySummary,
    this.quickSummary,
    this.faceliftNotes,
    required this.standardFeatures,
    required this.colorOptions,
    required this.galleryImages,
    required this.cardImageUrl,
    this.isDiscontinued = false,
    this.productionYears,
  });

  String get displayTitle => '$brand $modelName';

  String get discontinuedLabel =>
      productionYears != null && productionYears!.isNotEmpty
          ? 'Discontinued • ${productionYears!.replaceAll('-', '–')}'
          : 'Discontinued';

  String get formattedPrice => PriceFormatter.formatLakh(startingPriceLakh);

  double get numericMileage {
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(bestMileageDisplay ?? '');
    return match != null ? (double.tryParse(match.group(1)!) ?? 0) : 0;
  }

  factory CatalogModel.fromJson(Map<String, dynamic> json) =>
      CatalogModel.fromMap(json);

  factory CatalogModel.fromMap(Map<String, dynamic> map) {
    final startPrice = (map['starting_price_lakh'] as num?)?.toDouble() ?? 0.0;
    final maxPrice = (map['max_price_lakh'] as num?)?.toDouble();
    final brandStr = (map['brand'] ?? '').toString();
    final modelStr = (map['model_name'] ?? '').toString();
    final seatCount = (map['seating_capacity'] as num?)?.toInt() ?? 5;
    final bodyStr = map['body_type']?.toString();

    return CatalogModel(
      id: (map['id'] as num).toInt(),
      vehicleCategory: (map['vehicle_category'] ?? 'car').toString(),
      brand: brandStr,
      modelName: modelStr,
      slug: (map['slug'] ?? '').toString(),
      bodyType: bodyStr,
      seatingCapacity: seatCount,
      startingPriceLakh: startPrice,
      maxPriceLakh: maxPrice,
      launchStatus: (map['launch_status'] ?? 'popular').toString(),
      isPopular: map['is_popular'] == true || map['is_popular'] == 1,
      popularityRank: (map['popularity_rank'] as num?)?.toInt() ?? 999,
      fuelTypes: _decodeStringList(map['fuel_types'])
          .map(normalizeDisplayFuel)
          .where((f) => f.isNotEmpty)
          .toSet()
          .toList(),
      bestMileageDisplay: _sanitizeText(map['best_mileage_display']),
      engineSummary: _sanitizeText(map['engine_summary']),
      powerTorque: _sanitizeText(map['power_torque']),
      bootSpaceLitres: (map['boot_space_litres'] as num?)?.toInt(),
      warrantySummary: _sanitizeText(map['warranty_summary']),
      quickSummary: _sanitizeText(map['quick_summary']) ??
          '$brandStr $modelStr is a $seatCount-seater ${bodyStr ?? 'vehicle'} priced from ${PriceFormatter.formatLakhRange(startPrice, maxPrice)}.',
      faceliftNotes: _sanitizeText(map['facelift_notes']),
      standardFeatures: _decodeStringList(map['standard_features']),
      colorOptions: _decodeMapList(map['color_options']),
      galleryImages: _decodeGalleryList(map['gallery_images']),
      cardImageUrl: (map['card_image_url'] ?? '').toString(),
      isDiscontinued: map['is_discontinued'] == true || map['is_discontinued'] == 1,
      productionYears: _sanitizeText(map['production_years']),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'vehicle_category': vehicleCategory,
      'brand': brand,
      'model_name': modelName,
      'slug': slug,
      'body_type': bodyType,
      'seating_capacity': seatingCapacity,
      'starting_price_lakh': startingPriceLakh,
      'max_price_lakh': maxPriceLakh,
      'launch_status': launchStatus,
      'is_popular': isPopular ? 1 : 0,
      'popularity_rank': popularityRank,
      'fuel_types': jsonEncode(fuelTypes),
      'best_mileage_display': bestMileageDisplay,
      'engine_summary': engineSummary,
      'power_torque': powerTorque,
      'boot_space_litres': bootSpaceLitres,
      'warranty_summary': warrantySummary,
      'quick_summary': quickSummary,
      'facelift_notes': faceliftNotes,
      'standard_features': jsonEncode(standardFeatures),
      'color_options': jsonEncode(colorOptions),
      'gallery_images': jsonEncode(galleryImages),
      'card_image_url': cardImageUrl,
      'is_discontinued': isDiscontinued ? 1 : 0,
      'production_years': productionYears,
    };
  }
}

class CatalogVariant {
  final int id;
  final int modelId;
  final String variantName;
  final String? trimGroup;
  final bool isBaseModel;
  final double exShowroomPriceLakh;
  final String fuelType;
  final String transmission;
  final int? engineCc;
  final String? mileageDisplay;
  final List<String> keyAdditions;
  final Map<String, dynamic> fullSpecifications;
  final Map<String, dynamic> specifications;
  final Map<String, dynamic> features;

  const CatalogVariant({
    required this.id,
    required this.modelId,
    required this.variantName,
    this.trimGroup,
    required this.isBaseModel,
    required this.exShowroomPriceLakh,
    required this.fuelType,
    required this.transmission,
    this.engineCc,
    this.mileageDisplay,
    required this.keyAdditions,
    required this.fullSpecifications,
    this.specifications = const {},
    this.features = const {},
  });

  List<Map<String, String>> get includedFeatures =>
      _decodeFeatureItems(features['included']);

  List<Map<String, String>> get missingFeatures =>
      _decodeFeatureItems(features['not_included'] ?? features['missing']);

  double get estimatedOnRoadLakh {
    final rto = exShowroomPriceLakh * 0.10;
    final insurance = exShowroomPriceLakh * 0.04;
    return ((exShowroomPriceLakh + rto + insurance) * 100).round() / 100;
  }

  factory CatalogVariant.fromMap(Map<String, dynamic> map) {
    final normalizedFuel =
        normalizeDisplayFuel((map['fuel_type'] ?? 'Petrol').toString());
    final rawTrans = (map['transmission'] ?? '').toString().trim();
    final normalizedTrans = normalizedFuel == 'Electric'
        ? (rawTrans.isEmpty || rawTrans.toLowerCase() == 'manual'
            ? 'Automatic'
            : rawTrans)
        : (rawTrans.isEmpty ? 'Manual' : rawTrans);

    return CatalogVariant(
      id: (map['id'] as num).toInt(),
      modelId: (map['model_id'] as num).toInt(),
      variantName: (map['variant_name'] ?? '').toString(),
      trimGroup: map['trim_group']?.toString(),
      isBaseModel: map['is_base_model'] == true || map['is_base_model'] == 1,
      exShowroomPriceLakh: (map['ex_showroom_price_lakh'] as num?)?.toDouble() ?? 0.0,
      fuelType: normalizedFuel,
      transmission: normalizedTrans,
      engineCc: (map['engine_cc'] as num?)?.toInt(),
      mileageDisplay: map['mileage_display']?.toString(),
      keyAdditions: _decodeStringList(map['key_additions']),
      fullSpecifications: _decodeMap(map['full_specifications']),
      specifications: _decodeMap(map['specifications_json']),
      features: _decodeMap(map['features_json']),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'model_id': modelId,
      'variant_name': variantName,
      'trim_group': trimGroup,
      'is_base_model': isBaseModel ? 1 : 0,
      'ex_showroom_price_lakh': exShowroomPriceLakh,
      'fuel_type': fuelType,
      'transmission': transmission,
      'engine_cc': engineCc,
      'mileage_display': mileageDisplay,
      'key_additions': jsonEncode(keyAdditions),
      'full_specifications': jsonEncode(fullSpecifications),
      'specifications_json': jsonEncode(specifications),
      'features_json': jsonEncode(features),
    };
  }
}

class CatalogBrand {
  final String brand;
  final String slug;
  final String vehicleCategory;
  final String logoUrl;
  final int modelCount;

  const CatalogBrand({
    required this.brand,
    required this.slug,
    required this.vehicleCategory,
    required this.logoUrl,
    required this.modelCount,
  });

  factory CatalogBrand.fromMap(Map<String, dynamic> map) {
    return CatalogBrand(
      brand: (map['brand'] ?? '').toString(),
      slug: (map['slug'] ?? '').toString(),
      vehicleCategory: (map['vehicle_category'] ?? 'car').toString(),
      logoUrl: (map['logo_url'] ?? '').toString(),
      modelCount: (map['model_count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'brand': brand,
      'slug': slug,
      'vehicle_category': vehicleCategory,
      'logo_url': logoUrl,
      'model_count': modelCount,
    };
  }
}

class CatalogModelDetail {
  final CatalogModel model;
  final List<CatalogVariant> variants;

  const CatalogModelDetail({required this.model, required this.variants});
}

class HomeFeedData {
  final List<CatalogModel> popular;
  final List<CatalogModel> latest;
  final List<CatalogModel> upcoming;
  final List<CatalogModel> bestMileage;
  final List<CatalogModel> electric;
  final List<CatalogModel> cng;
  final List<CatalogModel> hybrid;

  const HomeFeedData({
    required this.popular,
    required this.latest,
    required this.upcoming,
    required this.bestMileage,
    required this.electric,
    required this.cng,
    required this.hybrid,
  });
}

String stripHtmlTags(String raw) {
  if (raw.isEmpty) return '';
  var s = raw
      .replaceAll(RegExp(r'</p>\s*<p[^>]*>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'&amp;', caseSensitive: false), '&')
      .replaceAll(RegExp(r'&quot;', caseSensitive: false), '"')
      .replaceAll(RegExp(r'&#0*39;|&apos;', caseSensitive: false), "'")
      .replaceAll(RegExp(r'&lt;', caseSensitive: false), '<')
      .replaceAll(RegExp(r'&gt;', caseSensitive: false), '>');
  s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '');
    return code != null ? String.fromCharCode(code) : '';
  });
  return s
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String? _sanitizeText(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map) {
    final nested = raw['summary'] ?? raw['description'] ?? raw['text'] ?? raw['content'] ?? raw['value'];
    return _sanitizeText(nested);
  }
  final s = stripHtmlTags(raw.toString());
  if (s.isEmpty || s == '[object Object]' || s.contains('[object Object]')) {
    return null;
  }
  return s;
}

List<String> _decodeStringList(dynamic raw) {
  if (raw == null) return const [];
  if (raw is List) return raw.map((e) => e.toString()).toList();
  if (raw is String && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => e.toString()).toList();
    } catch (_) {}
  }
  return const [];
}

List<Map<String, dynamic>> _decodeMapList(dynamic raw) {
  if (raw == null) return const [];
  if (raw is List) {
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }
  if (raw is String && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
  }
  return const [];
}

List<Map<String, dynamic>> _decodeGalleryList(dynamic raw) {
  dynamic decoded = raw;
  if (raw is String && raw.isNotEmpty) {
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const [];
    }
  }
  if (decoded is! List) return const [];
  return decoded.map<Map<String, dynamic>>((item) {
    if (item is Map) return Map<String, dynamic>.from(item);
    return {'url': item.toString(), 'label': 'Gallery'};
  }).where((m) => (m['url'] ?? '').toString().isNotEmpty).toList();
}

List<Map<String, String>> _decodeFeatureItems(dynamic raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((m) {
    return {
      'category': (m['category'] ?? 'Features').toString(),
      'name': (m['name'] ?? '').toString(),
      'value': (m['value'] ?? '').toString(),
    };
  }).where((m) => m['name']!.isNotEmpty).toList();
}

Map<String, dynamic> _decodeMap(dynamic raw) {
  if (raw == null) return const {};
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is String && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  return const {};
}
