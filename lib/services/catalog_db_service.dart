import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../config/api_config.dart';
import '../models/catalog_models.dart';

class VehicleFilterCriteria {
  final String category;
  final String? budgetLabel;
  final double? minBudgetLakh;
  final double? maxBudgetLakh;
  final String? bodyStyle;
  final Set<String> bodyTypes;
  final String? fuel;
  final Set<String> fuels;
  final String? transmission;
  final Set<String> transmissions;
  final Set<String> brands;
  final Set<String> features;
  final Set<String> engineBrackets;
  final Set<String> evRanges;

  const VehicleFilterCriteria({
    required this.category,
    this.budgetLabel,
    this.minBudgetLakh,
    this.maxBudgetLakh,
    this.bodyStyle,
    this.bodyTypes = const {},
    this.fuel,
    this.fuels = const {},
    this.transmission,
    this.transmissions = const {},
    this.brands = const {},
    this.features = const {},
    this.engineBrackets = const {},
    this.evRanges = const {},
  });

  Set<String> get effectiveBodyTypes => bodyTypes.isNotEmpty
      ? bodyTypes
      : (bodyStyle != null && bodyStyle!.trim().isNotEmpty
          ? {bodyStyle!.trim()}
          : const {});

  Set<String> get effectiveFuels => fuels.isNotEmpty
      ? fuels
      : (fuel != null && fuel!.trim().isNotEmpty
          ? {fuel!.trim()}
          : const {});

  Set<String> get effectiveTransmissions => transmissions.isNotEmpty
      ? transmissions
      : (transmission != null && transmission!.trim().isNotEmpty
          ? {transmission!.trim()}
          : const {});

  bool get hasBudgetFilter =>
      budgetLabel != null ||
      (minBudgetLakh != null && maxBudgetLakh != null);

  bool get hasAnyFilter =>
      hasBudgetFilter ||
      effectiveBodyTypes.isNotEmpty ||
      effectiveFuels.isNotEmpty ||
      effectiveTransmissions.isNotEmpty ||
      brands.isNotEmpty ||
      features.isNotEmpty ||
      engineBrackets.isNotEmpty ||
      evRanges.isNotEmpty;

  int get activeFilterCount =>
      (hasBudgetFilter ? 1 : 0) +
      effectiveBodyTypes.length +
      effectiveFuels.length +
      effectiveTransmissions.length +
      brands.length +
      features.length +
      engineBrackets.length +
      evRanges.length;

  VehicleFilterCriteria copyWith({
    String? category,
    String? budgetLabel,
    double? minBudgetLakh,
    double? maxBudgetLakh,
    String? bodyStyle,
    Set<String>? bodyTypes,
    String? fuel,
    Set<String>? fuels,
    String? transmission,
    Set<String>? transmissions,
    Set<String>? brands,
    Set<String>? features,
    Set<String>? engineBrackets,
    Set<String>? evRanges,
    bool clearBudget = false,
    bool clearBodyStyle = false,
    bool clearFuel = false,
    bool clearTransmission = false,
  }) {
    return VehicleFilterCriteria(
      category: category ?? this.category,
      budgetLabel: clearBudget ? null : (budgetLabel ?? this.budgetLabel),
      minBudgetLakh:
          clearBudget ? null : (minBudgetLakh ?? this.minBudgetLakh),
      maxBudgetLakh:
          clearBudget ? null : (maxBudgetLakh ?? this.maxBudgetLakh),
      bodyStyle: clearBodyStyle ? null : (bodyStyle ?? this.bodyStyle),
      bodyTypes: clearBodyStyle ? const {} : (bodyTypes ?? this.bodyTypes),
      fuel: clearFuel ? null : (fuel ?? this.fuel),
      fuels: clearFuel ? const {} : (fuels ?? this.fuels),
      transmission:
          clearTransmission ? null : (transmission ?? this.transmission),
      transmissions: clearTransmission
          ? const {}
          : (transmissions ?? this.transmissions),
      brands: brands ?? this.brands,
      features: features ?? this.features,
      engineBrackets: engineBrackets ?? this.engineBrackets,
      evRanges: evRanges ?? this.evRanges,
    );
  }
}

class VehicleComparisonPair {
  final CatalogModel left;
  final CatalogModel right;

  const VehicleComparisonPair({
    required this.left,
    required this.right,
  });
}

class FilteredVehicleMatch {
  final CatalogModel model;
  final int totalVariantCount;
  final int matchingVariantCount;
  final CatalogVariant? bestMatchingVariant;
  final List<String> distinctVariantFuels;
  final List<String> matchedFeatures;

  const FilteredVehicleMatch({
    required this.model,
    required this.totalVariantCount,
    required this.matchingVariantCount,
    required this.bestMatchingVariant,
    required this.distinctVariantFuels,
    required this.matchedFeatures,
  });
}

class CatalogDbService {
  CatalogDbService._();
  static final CatalogDbService instance = CatalogDbService._();

  static const String _dbName = 'torqx_auto_catalog.db';
  static const String _seedAssetPath = 'assets/catalog/vehicles_seed.json.gz';
  static const Duration _resumeThrottle = Duration(minutes: 15);
  static const String _recentCarSlugsKey = 'recent_car_slugs';
  static const String _recentBikeSlugsKey = 'recent_bike_slugs';

  /// Incremented whenever [syncFromServer] updates the local SQLite catalog.
  final ValueNotifier<int> syncVersion = ValueNotifier<int>(0);

  /// Incremented whenever recent vehicle history changes.
  final ValueNotifier<int> recentVersion = ValueNotifier<int>(0);

  Database? _db;
  Future<Database>? _initFuture;
  bool _syncInFlight = false;
  DateTime? _lastSyncCompletedAt;

  Future<Database> get database {
    if (_db != null) return Future.value(_db!);
    _initFuture ??= _openAndSeedIfNeeded();
    return _initFuture!;
  }

  Future<Database> _openAndSeedIfNeeded() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = '${dir.path}${Platform.pathSeparator}$_dbName';

    var needsReseed = false;
    final db = await openDatabase(
      dbPath,
      version: 15,
      onCreate: (db, version) async {
        await _createAllTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 15) {
          await db.execute('DROP TABLE IF EXISTS variants');
          await db.execute('DROP TABLE IF EXISTS models');
          await db.execute('DROP TABLE IF EXISTS brands');
          await _createAllTables(db);
          needsReseed = true;
        }
      },
    );

    if (needsReseed) {
      await _seedFromCompressedAsset(db);
    } else {
      final countResult = await db.rawQuery('SELECT COUNT(*) AS cnt FROM models');
      final existingCount = (countResult.first['cnt'] as num?)?.toInt() ?? 0;
      final brandCountResult = await db.rawQuery('SELECT COUNT(*) AS cnt FROM brands');
      final existingBrandCount = (brandCountResult.first['cnt'] as num?)?.toInt() ?? 0;

      if (existingCount == 0 || existingBrandCount == 0) {
        await _seedFromCompressedAsset(db);
      }
    }

    _db = db;
    return db;
  }

  Future<void> _createAllTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS models (
        id INTEGER PRIMARY KEY,
        vehicle_category TEXT NOT NULL,
        brand TEXT NOT NULL,
        model_name TEXT NOT NULL,
        slug TEXT UNIQUE NOT NULL,
        body_type TEXT,
        seating_capacity INTEGER DEFAULT 5,
        starting_price_lakh REAL NOT NULL,
        max_price_lakh REAL,
        launch_status TEXT DEFAULT 'popular',
        is_popular INTEGER DEFAULT 0,
        popularity_rank INTEGER DEFAULT 999,
        fuel_types TEXT,
        best_mileage_display TEXT,
        engine_summary TEXT,
        power_torque TEXT,
        boot_space_litres INTEGER,
        warranty_summary TEXT,
        quick_summary TEXT,
        facelift_notes TEXT,
        standard_features TEXT,
        color_options TEXT,
        gallery_images TEXT,
        card_image_url TEXT NOT NULL,
        is_discontinued INTEGER DEFAULT 0,
        production_years TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS variants (
        id INTEGER PRIMARY KEY,
        model_id INTEGER NOT NULL,
        variant_name TEXT NOT NULL,
        trim_group TEXT,
        is_base_model INTEGER DEFAULT 0,
        ex_showroom_price_lakh REAL NOT NULL,
        fuel_type TEXT NOT NULL,
        transmission TEXT NOT NULL,
        engine_cc INTEGER,
        mileage_display TEXT,
        key_additions TEXT,
        full_specifications TEXT,
        specifications_json TEXT,
        features_json TEXT
      )
    ''');

    await _createBrandsTable(db);

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_models_cat_rank ON models (vehicle_category, popularity_rank)',
    );
    await db.execute('CREATE INDEX IF NOT EXISTS idx_models_slug ON models (slug)');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_variants_model_price ON variants (model_id, ex_showroom_price_lakh)',
    );
  }

  Future<void> _createBrandsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS brands (
        brand TEXT NOT NULL,
        slug TEXT NOT NULL,
        vehicle_category TEXT NOT NULL,
        logo_url TEXT NOT NULL,
        model_count INTEGER DEFAULT 0,
        PRIMARY KEY (slug, vehicle_category)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_brands_cat_count ON brands (vehicle_category, model_count)',
    );
  }

  Future<void> _seedFromCompressedAsset(Database db) async {
    final byteData = await rootBundle.load(_seedAssetPath);
    final gzBytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    final parsed = await compute(_parseCompressedCatalogSeed, gzBytes);
    await _replaceCatalogData(db, parsed.models, parsed.variants, parsed.brands);
  }

  Future<void> _replaceCatalogData(
    Database db,
    List<CatalogModel> models,
    List<CatalogVariant> variants,
    List<CatalogBrand> brands,
  ) async {
    await db.transaction((txn) async {
      await txn.delete('variants');
      await txn.delete('models');
      await txn.delete('brands');
    });

    const chunkSize = 250;

    for (int i = 0; i < brands.length; i += chunkSize) {
      final end = (i + chunkSize < brands.length) ? i + chunkSize : brands.length;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            'brands',
            brands[j].toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
      await Future<void>.delayed(Duration.zero);
    }

    for (int i = 0; i < models.length; i += chunkSize) {
      final end = (i + chunkSize < models.length) ? i + chunkSize : models.length;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            'models',
            models[j].toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
      await Future<void>.delayed(Duration.zero);
    }

    for (int i = 0; i < variants.length; i += chunkSize) {
      final end = (i + chunkSize < variants.length) ? i + chunkSize : variants.length;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            'variants',
            variants[j].toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Silent background sync from `/api/catalog/sync` without blocking UI.
  /// Runs immediately on cold launch; throttled to 15 minutes on resume unless [force] is true.
  Future<bool> syncFromServer({bool force = false}) async {
    if (_syncInFlight) return false;
    if (!force &&
        _lastSyncCompletedAt != null &&
        DateTime.now().difference(_lastSyncCompletedAt!) < _resumeThrottle) {
      return false;
    }
    _syncInFlight = true;
    try {
      final db = await database;
      final uri = Uri.parse('${ApiConfig.baseUrl}/catalog/sync');
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return false;

      final parsed = await compute(_parseCatalogSyncJson, response.body);
      if (!parsed.success || parsed.models.isEmpty) return false;

      await _replaceCatalogData(db, parsed.models, parsed.variants, parsed.brands);
      _lastSyncCompletedAt = DateTime.now();
      syncVersion.value++;
      return true;
    } catch (e) {
      debugPrint('[CatalogDbService] Background sync skipped: $e');
      return false;
    } finally {
      _syncInFlight = false;
    }
  }

  Future<HomeFeedData> getHomeFeed({required String category}) async {
    final db = await database;
    final normalizedCat = category == 'bike' ? 'bike' : 'car';

    final allCatRows = await db.query(
      'models',
      where: 'vehicle_category = ? AND is_discontinued = 0 AND starting_price_lakh > 0',
      whereArgs: [normalizedCat],
      orderBy: 'popularity_rank ASC, id ASC',
    );

    final models = allCatRows.map(CatalogModel.fromMap).toList();

    final popular = models.take(12).toList();

    final latestByStatus = models
        .where((m) => m.launchStatus == 'latest')
        .toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    final latest = (latestByStatus.isNotEmpty
            ? latestByStatus
            : (List<CatalogModel>.from(models)..sort((a, b) => b.id.compareTo(a.id))))
        .take(12)
        .toList();

    final upcoming = models
        .where((m) => m.launchStatus == 'upcoming')
        .take(12)
        .toList();

    final bestMileage = models
        .where((m) => m.numericMileage > 0)
        .toList()
      ..sort((a, b) => b.numericMileage.compareTo(a.numericMileage));

    List<CatalogModel> byFuel(String fuel) => models
        .where(
          (m) => m.fuelTypes.any(
            (f) => f.toLowerCase() == fuel.toLowerCase(),
          ),
        )
        .take(12)
        .toList();

    return HomeFeedData(
      popular: popular,
      latest: latest,
      upcoming: upcoming,
      bestMileage: bestMileage.take(12).toList(),
      electric: byFuel('Electric'),
      cng: byFuel('CNG'),
      hybrid: byFuel('Hybrid'),
    );
  }

  static String normalizeSearchQuery(String raw) {
    var s = raw.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
    if (s.isEmpty) return '';
    final replacements = <MapEntry<RegExp, String>>[
      MapEntry(RegExp(r'\bmahindra\s*&\s*mahindra\b'), 'mahindra'),
      MapEntry(RegExp(r'\bhero\s+honda\b'), 'hero'),
      MapEntry(RegExp(r'\bmaruthi\b'), 'maruti'),
      MapEntry(RegExp(r'\bsuzki\b'), 'suzuki'),
      MapEntry(RegExp(r'\broyalenfield\b'), 'royal enfield'),
      MapEntry(RegExp(r'\benfeild\b'), 'enfield'),
      MapEntry(RegExp(r'^re\s+'), 'royal enfield '),
      MapEntry(RegExp(r'\s+re\s+'), ' royal enfield '),
      MapEntry(RegExp(r'\bhyndai\b'), 'hyundai'),
      MapEntry(RegExp(r'\bhundai\b'), 'hyundai'),
      MapEntry(RegExp(r'\bvolkswagon\b'), 'volkswagen'),
      MapEntry(RegExp(r'\bvw\b'), 'volkswagen'),
      MapEntry(RegExp(r'\bchevy\b'), 'chevrolet'),
      MapEntry(RegExp(r'\bwagonr\b'), 'wagon r'),
      MapEntry(RegExp(r'\bxuv500\b'), 'xuv 500'),
      MapEntry(RegExp(r'\bxuv700\b'), 'xuv 700'),
      MapEntry(RegExp(r'\brx100\b'), 'rx 100'),
    ];
    for (final entry in replacements) {
      s = s.replaceAll(entry.key, entry.value);
    }
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<List<CatalogModel>> searchModels({
    String query = '',
    String? category,
    String? fuel,
    double? maxPrice,
    int limit = 40,
    bool includeZeroPrice = false,
  }) async {
    final db = await database;
    final whereParts = <String>[
      if (!includeZeroPrice) 'starting_price_lakh > 0',
    ];
    final whereArgs = <Object?>[];

    final normalizedQ = normalizeSearchQuery(query);
    final tokens = normalizedQ.isEmpty
        ? const <String>[]
        : normalizedQ.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isNotEmpty) {
      for (final tok in tokens) {
        final cleanTok = tok.replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (cleanTok.isNotEmpty && cleanTok != tok) {
          whereParts.add(
            "(LOWER(brand || ' ' || model_name) LIKE ? OR REPLACE(REPLACE(LOWER(brand || model_name), ' ', ''), '-', '') LIKE ?)",
          );
          whereArgs.addAll(['%$tok%', '%$cleanTok%']);
        } else {
          whereParts.add(
            "(LOWER(brand || ' ' || model_name) LIKE ? OR REPLACE(LOWER(brand || model_name), ' ', '') LIKE ?)",
          );
          whereArgs.addAll(['%$tok%', '%$tok%']);
        }
      }
    }
    if (category == 'car' || category == 'bike') {
      whereParts.add('vehicle_category = ?');
      whereArgs.add(category);
    }
    if (fuel != null && fuel.trim().isNotEmpty) {
      whereParts.add('LOWER(fuel_types) LIKE ?');
      whereArgs.add('%${fuel.trim().toLowerCase()}%');
    }
    if (maxPrice != null && maxPrice > 0) {
      whereParts.add('starting_price_lakh <= ?');
      whereArgs.add(maxPrice);
    }

    final whereClause =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final orderArgs = <Object?>[];
    String orderClause = 'ORDER BY is_discontinued ASC, popularity_rank ASC, id ASC';
    if (normalizedQ.isNotEmpty) {
      orderClause =
          "ORDER BY is_discontinued ASC, (CASE WHEN LOWER(model_name) = ? THEN 0 WHEN LOWER(model_name) LIKE ? THEN 1 WHEN LOWER(brand || ' ' || model_name) LIKE ? THEN 2 ELSE 3 END) ASC, popularity_rank ASC, id ASC";
      orderArgs.addAll([normalizedQ, '$normalizedQ%', '$normalizedQ%']);
    }

    final rows = await db.rawQuery(
      'SELECT * FROM models $whereClause $orderClause LIMIT ?',
      [...whereArgs, ...orderArgs, limit],
    );

    return rows.map(CatalogModel.fromMap).toList();
  }

  Future<CatalogModelDetail?> getModelDetail(String slug) async {
    final db = await database;
    final modelRows = await db.query(
      'models',
      where: 'slug = ?',
      whereArgs: [slug.trim().toLowerCase()],
      limit: 1,
    );
    if (modelRows.isEmpty) return null;

    final model = CatalogModel.fromMap(modelRows.first);
    final variantRows = await db.query(
      'variants',
      where: 'model_id = ?',
      whereArgs: [model.id],
      orderBy: 'ex_showroom_price_lakh ASC, id ASC',
    );

    final allVariants = variantRows.map(CatalogVariant.fromMap).toList();
    final pricedVariants =
        allVariants.where((v) => v.exShowroomPriceLakh > 0).toList();

    return CatalogModelDetail(
      model: model,
      variants: pricedVariants.isNotEmpty ? pricedVariants : allVariants,
    );
  }

  /// Fetches fresh model + variants (including HD gallery & color renders) from
  /// `/api/catalog/models/:slug`, caches them into SQLite, and returns them.
  Future<CatalogModelDetail?> fetchAndCacheModelDetail(String slug) async {
    final normalizedSlug = slug.trim().toLowerCase();
    if (normalizedSlug.isEmpty) return null;
    try {
      final db = await database;
      final uri = Uri.parse('${ApiConfig.baseUrl}/catalog/models/$normalizedSlug');
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final parsed = await compute(_parseModelDetailJson, response.body);
      if (parsed == null) return null;

      final model = parsed.model;
      final variants = parsed.variants;

      await db.transaction((txn) async {
        await txn.insert(
          'models',
          model.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (variants.isNotEmpty) {
          await txn.delete('variants', where: 'model_id = ?', whereArgs: [model.id]);
        }
      });

      const chunkSize = 250;
      for (int i = 0; i < variants.length; i += chunkSize) {
        final end = (i + chunkSize < variants.length) ? i + chunkSize : variants.length;
        await db.transaction((txn) async {
          final batch = txn.batch();
          for (int j = i; j < end; j++) {
            batch.insert(
              'variants',
              variants[j].toSqliteMap(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          await batch.commit(noResult: true);
        });
        await Future<void>.delayed(Duration.zero);
      }

      return parsed;
    } catch (e) {
      debugPrint('[CatalogDbService] fetchAndCacheModelDetail skipped: $e');
      return null;
    }
  }

  Future<CatalogVariant?> getVariantById(int variantId) async {
    final db = await database;
    final rows = await db.query(
      'variants',
      where: 'id = ?',
      whereArgs: [variantId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CatalogVariant.fromMap(rows.first);
  }

  Future<List<CatalogVariant>> getVariantsForModel(int modelId) async {
    final db = await database;
    final rows = await db.query(
      'variants',
      where: 'model_id = ?',
      whereArgs: [modelId],
      orderBy: 'ex_showroom_price_lakh ASC, id ASC',
    );
    final allVariants = rows.map(CatalogVariant.fromMap).toList();
    final pricedVariants =
        allVariants.where((v) => v.exShowroomPriceLakh > 0).toList();
    return pricedVariants.isNotEmpty ? pricedVariants : allVariants;
  }

  Future<String?> getBrandLogoUrl(String brand, String category) async {
    final db = await database;
    final rows = await db.query(
      'brands',
      columns: ['logo_url'],
      where: 'LOWER(brand) = ? AND vehicle_category = ?',
      whereArgs: [brand.trim().toLowerCase(), category == 'bike' ? 'bike' : 'car'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final url = (rows.first['logo_url'] ?? '').toString().trim();
    return url.isEmpty ? null : url;
  }

  Future<List<CatalogBrand>> getBrands({required String category}) async {
    final db = await database;
    final hasFilter = category != 'all';
    final catArg = category == 'bike' ? 'bike' : 'car';
    final rows = await db.rawQuery(
      '''
      SELECT b.brand, b.slug, b.vehicle_category, b.logo_url, b.model_count,
             COALESCE(SUM(CASE WHEN m.is_discontinued = 0 AND m.starting_price_lakh > 0 THEN 1 ELSE 0 END), 0) AS active_count
      FROM brands b
      LEFT JOIN models m
        ON LOWER(m.brand) = LOWER(b.brand)
        AND m.vehicle_category = b.vehicle_category
      ${hasFilter ? 'WHERE b.vehicle_category = ?' : ''}
      GROUP BY b.brand, b.slug, b.vehicle_category, b.logo_url, b.model_count
      HAVING COALESCE(SUM(CASE WHEN m.starting_price_lakh > 0 THEN 1 ELSE 0 END), 0) > 0
      ORDER BY
        CASE WHEN COALESCE(SUM(CASE WHEN m.is_discontinued = 0 AND m.starting_price_lakh > 0 THEN 1 ELSE 0 END), 0) > 0 THEN 0 ELSE 1 END ASC,
        active_count DESC,
        b.model_count DESC,
        b.brand ASC
      ''',
      hasFilter ? [catArg] : null,
    );
    return rows.map(CatalogBrand.fromMap).toList();
  }

  Future<List<CatalogModel>> getModelsByBrand(
    String brand, {
    String? category,
  }) async {
    final db = await database;
    final whereParts = <String>[
      'LOWER(brand) = ?',
      'starting_price_lakh > 0',
    ];
    final whereArgs = <Object?>[brand.trim().toLowerCase()];
    if (category == 'car' || category == 'bike') {
      whereParts.add('vehicle_category = ?');
      whereArgs.add(category);
    }
    final rows = await db.query(
      'models',
      where: whereParts.join(' AND '),
      whereArgs: whereArgs,
      orderBy: 'is_discontinued ASC, popularity_rank ASC, starting_price_lakh ASC',
    );
    return rows.map(CatalogModel.fromMap).toList();
  }

  Future<Map<int, int>> getVariantCountsForModels(List<int> modelIds) async {
    if (modelIds.isEmpty) return const {};
    final db = await database;
    final placeholders = List.filled(modelIds.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT model_id, COUNT(*) AS cnt FROM variants WHERE model_id IN ($placeholders) GROUP BY model_id',
      modelIds,
    );
    return {
      for (final r in rows)
        (r['model_id'] as num).toInt(): (r['cnt'] as num).toInt(),
    };
  }

  String _recentKeyForCategory(String category) =>
      category.toLowerCase().trim() == 'bike'
          ? _recentBikeSlugsKey
          : _recentCarSlugsKey;

  Future<void> recordRecentVehicle(CatalogModel model) async {
    if (model.slug.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final key = _recentKeyForCategory(model.vehicleCategory);
    final slugs = List<String>.from(prefs.getStringList(key) ?? const []);
    slugs.removeWhere((s) => s == model.slug);
    slugs.insert(0, model.slug);
    if (slugs.length > 5) {
      slugs.removeRange(5, slugs.length);
    }
    await prefs.setStringList(key, slugs);
    recentVersion.value++;
  }

  Future<List<CatalogModel>> getRecentVehicles({required String category}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _recentKeyForCategory(category);
    final slugs = (prefs.getStringList(key) ?? const []).take(5).toList();
    if (slugs.isEmpty) return const [];

    final db = await database;
    final placeholders = List.filled(slugs.length, '?').join(',');
    final rows = await db.query(
      'models',
      where: 'slug IN ($placeholders) AND starting_price_lakh > 0',
      whereArgs: slugs,
    );
    final bySlug = {
      for (final r in rows)
        (r['slug'] ?? '').toString(): CatalogModel.fromMap(r),
    };
    final validModels =
        slugs.map((s) => bySlug[s]).whereType<CatalogModel>().toList();
    if (validModels.length != slugs.length) {
      await prefs.setStringList(
        key,
        validModels.map((m) => m.slug).toList(),
      );
    }
    return validModels;
  }

  Future<void> clearRecentVehicles({required String category}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_recentKeyForCategory(category));
    recentVersion.value++;
  }

  static const Map<String, List<String>> carFeatureKeywords = {
    'Sunroof': ['sunroof', 'moonroof', 'panoramic'],
    'Sunroof / Moonroof': ['sunroof', 'moonroof', 'panoramic'],
    '360° Camera': ['360', 'surround view'],
    'ADAS': [
      'adas',
      'lane keep',
      'adaptive cruise',
      'autonomous emergency',
      'blind spot',
    ],
    'Ventilated Seats': ['ventilated'],
    'Cruise Control': ['cruise control'],
    'Touchscreen & CarPlay': ['touchscreen', 'carplay', 'android auto'],
    'Touchscreen Infotainment': ['touchscreen', 'infotainment'],
    'Apple CarPlay / Android Auto': ['carplay', 'android auto'],
    '6 Airbags': ['6 airbags', '7 airbags', '8 airbags', 'curtain airbags'],
    'Auto Climate Control': ['automatic climate', 'auto ac', 'dual zone'],
    'Automatic Climate Control': [
      'automatic climate',
      'auto ac',
      'dual zone',
      'climate control',
    ],
    'Wireless Charger': ['wireless charg'],
    'Rear AC Vents': ['rear ac'],
    'Alloy Wheels': ['alloy'],
    'LED Headlamps': ['led headlamp', 'led projector', 'led headlight'],
    'ABS with EBD': ['abs', 'ebd', 'anti-lock'],
    'Electronic Stability Control (ESC)': [
      'esc',
      'esp',
      'electronic stability',
      'stability control',
    ],
    'Hill Hold Assist': ['hill hold', 'hill start', 'hill assist'],
    'Tyre Pressure Monitoring (TPMS)': [
      'tpms',
      'tyre pressure',
      'tire pressure',
    ],
    'Reverse Camera': [
      'reverse camera',
      'rear camera',
      'rear view camera',
      'parking camera',
    ],
    'Push Button Start': [
      'push button',
      'keyless start',
      'engine start/stop',
      'start stop button',
    ],
    'Digital Instrument Cluster': [
      'digital instrument',
      'digital cluster',
      'tft',
      'digital driver',
    ],
    'Steering-Mounted Controls': [
      'steering mounted',
      'steering-mounted',
      'audio controls on steering',
    ],
  };

  static const Map<String, List<String>> bikeFeatureKeywords = {
    'ABS': ['abs', 'anti-lock'],
    'Dual-Channel ABS': ['dual-channel abs', 'dual channel abs', 'switchable abs'],
    'Single-Channel ABS': ['single-channel abs', 'single channel abs', 'abs'],
    'Traction Control': ['traction'],
    'Disc Brakes': ['disc'],
    'Digital Cluster': ['digital', 'tft', 'lcd'],
    'TFT / Digital Cluster': ['digital', 'tft', 'lcd'],
    'Bluetooth / Navigation': ['bluetooth', 'navigation', 'turn-by-turn'],
    'Bluetooth & Navigation': ['bluetooth', 'navigation', 'turn-by-turn'],
    'LED Headlight': ['led'],
    'LED Headlamps': ['led'],
    'Alloy Wheels': ['alloy'],
    'Cruise Control': ['cruise control'],
    'USB Charging': ['usb'],
    'Quickshifter': ['quickshifter'],
    'Quickshifter / Traction Control': ['quickshifter', 'traction'],
  };

  ({String whereSql, List<Object?> args}) _buildModelLevelWhereClause(
    VehicleFilterCriteria criteria,
  ) {
    final normalizedCat = criteria.category == 'bike' ? 'bike' : 'car';
    final parts = <String>[
      'is_discontinued = 0',
      'starting_price_lakh > 0',
      'vehicle_category = ?',
    ];
    final args = <Object?>[normalizedCat];

    if (criteria.brands.isNotEmpty) {
      final placeholders = List.filled(criteria.brands.length, '?').join(',');
      parts.add('LOWER(brand) IN ($placeholders)');
      args.addAll(criteria.brands.map((b) => b.trim().toLowerCase()));
    }

    final bodyTypes = criteria.effectiveBodyTypes;
    if (bodyTypes.isNotEmpty) {
      final orParts = <String>[];
      for (final rawBs in bodyTypes) {
        final bs = rawBs.trim().toLowerCase();
        if (bs.isEmpty) continue;
        if (bs == 'muv' || bs == 'muv/mpv') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%muv%' OR LOWER(COALESCE(body_type, '')) LIKE '%mpv%')",
          );
        } else if (bs == 'sub-compact suv') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%sub-compact%' OR LOWER(COALESCE(body_type, '')) LIKE '%subcompact%' OR LOWER(COALESCE(body_type, '')) LIKE '%micro%')",
          );
        } else if (bs == 'compact suv') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%compact suv%' OR LOWER(COALESCE(body_type, '')) LIKE '%mid%suv%')",
          );
        } else if (bs == 'full-size suv') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%full-size%' OR LOWER(COALESCE(body_type, '')) LIKE '%full size%' OR LOWER(COALESCE(body_type, '')) LIKE '%large suv%')",
          );
        } else if (bs == 'suv coupe') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%coupe suv%' OR LOWER(COALESCE(body_type, '')) LIKE '%suv coupe%')",
          );
        } else if (bs == 'coupe & convertible') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%coupe%' OR LOWER(COALESCE(body_type, '')) LIKE '%convertible%')",
          );
        } else if (bs == 'sports') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%sport%' OR LOWER(COALESCE(body_type, '')) LIKE '%super%' OR LOWER(COALESCE(body_type, '')) LIKE '%naked%')",
          );
        } else if (bs == 'commuter') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%commuter%' OR LOWER(COALESCE(body_type, '')) LIKE '%street%')",
          );
        } else if (bs == 'adventure') {
          orParts.add(
            "(LOWER(COALESCE(body_type, '')) LIKE '%adventure%' OR LOWER(COALESCE(body_type, '')) LIKE '%adv%')",
          );
        } else {
          orParts.add("LOWER(COALESCE(body_type, '')) LIKE ?");
          args.add('%$bs%');
        }
      }
      if (orParts.isNotEmpty) {
        parts.add('(${orParts.join(' OR ')})');
      }
    }

    return (whereSql: parts.join(' AND '), args: args);
  }

  String _normalizeFuelBucket(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('electric') || lower.contains('kwh') || lower == 'ev') {
      return 'Electric';
    }
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('diesel')) return 'Diesel';
    if (lower.contains('petrol')) return 'Petrol';
    final trimmed = raw.trim();
    return trimmed.isEmpty ? 'Petrol' : trimmed;
  }

  bool _matchesAnyFuel(String raw, Set<String> targets) {
    if (targets.isEmpty) return true;
    final bucket = _normalizeFuelBucket(raw);
    final lower = raw.toLowerCase();
    for (final target in targets) {
      if (target == 'Full/Strong Hybrid') {
        if (lower.contains('hybrid') && !lower.contains('plug')) return true;
      } else if (target == 'Plug-In Hybrid') {
        if (lower.contains('plug')) return true;
      } else if (bucket == target) {
        return true;
      }
    }
    return false;
  }

  bool _matchesAnyTransmission(String raw, Set<String> targets) {
    if (targets.isEmpty) return true;
    final lower = raw.toLowerCase();
    for (final target in targets) {
      if (target == 'Manual' || target == 'Geared (Manual)') {
        if (lower.contains('manual')) return true;
      } else if (target == 'Automatic' || target == 'Gearless (Automatic)') {
        if (lower.contains('auto') ||
            lower.contains('cvt') ||
            lower.contains('dct') ||
            lower.contains('amt') ||
            lower.contains('imt') ||
            lower.contains('dsg')) {
          return true;
        }
      } else if (target == 'Semi-Automatic') {
        if (lower.contains('imt') ||
            lower.contains('semi') ||
            lower.contains('amt')) {
          return true;
        }
      } else if (target == 'DCT') {
        if (lower.contains('dct') || lower.contains('dsg')) return true;
      } else if (target == 'CVT') {
        if (lower.contains('cvt')) return true;
      } else if (target == 'AMT') {
        if (lower.contains('amt') || lower.contains('ags')) return true;
      } else if (target == 'TC') {
        if (lower.contains('tc') ||
            lower.contains('torque converter') ||
            (lower.contains('automatic') &&
                !lower.contains('dct') &&
                !lower.contains('cvt') &&
                !lower.contains('amt'))) {
          return true;
        }
      }
    }
    return false;
  }

  bool _matchesEngineBrackets(int? engineCc, Set<String> brackets) {
    if (brackets.isEmpty) return true;
    if (engineCc == null || engineCc <= 0) return false;
    for (final b in brackets) {
      switch (b) {
        case 'Under 1000cc':
          if (engineCc < 1000) return true;
          break;
        case '1000–1500cc':
          if (engineCc >= 1000 && engineCc <= 1500) return true;
          break;
        case '1500–2000cc':
          if (engineCc > 1500 && engineCc <= 2000) return true;
          break;
        case 'Above 2000cc':
          if (engineCc > 2000) return true;
          break;
        case 'Under 125cc':
          if (engineCc < 125) return true;
          break;
        case '125–200cc':
          if (engineCc >= 125 && engineCc <= 200) return true;
          break;
        case '200–400cc':
          if (engineCc > 200 && engineCc <= 400) return true;
          break;
        case 'Above 400cc':
          if (engineCc > 400) return true;
          break;
      }
    }
    return false;
  }

  bool _matchesEvRanges(
    CatalogVariant v,
    CatalogModel m,
    Set<String> evRanges,
  ) {
    if (evRanges.isEmpty) return true;
    if (_normalizeFuelBucket(v.fuelType) != 'Electric') return false;
    final raw = (v.mileageDisplay ?? m.bestMileageDisplay ?? '').toLowerCase();
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    if (match == null) return false;
    final km = double.tryParse(match.group(1)!) ?? 0;
    for (final r in evRanges) {
      if (r == '300+ km' && km >= 300) return true;
      if (r == '400+ km' && km >= 400) return true;
    }
    return false;
  }

  Future<List<String>> getAvailableBrands({required String category}) async {
    final db = await database;
    final normalizedCat = category == 'bike' ? 'bike' : 'car';
    final rows = await db.rawQuery(
      'SELECT DISTINCT brand FROM models WHERE is_discontinued = 0 AND starting_price_lakh > 0 AND vehicle_category = ? ORDER BY brand ASC',
      [normalizedCat],
    );
    return rows
        .map((r) => (r['brand'] ?? '').toString().trim())
        .where((b) => b.isNotEmpty)
        .toList();
  }

  Future<List<FilteredVehicleMatch>> filterVehiclesWithFeatures(
    VehicleFilterCriteria criteria,
  ) async {
    final db = await database;
    final built = _buildModelLevelWhereClause(criteria);
    final rows = await db.rawQuery(
      'SELECT * FROM models WHERE ${built.whereSql} ORDER BY popularity_rank ASC, starting_price_lakh ASC, id ASC',
      built.args,
    );
    final models = rows.map(CatalogModel.fromMap).toList();
    if (models.isEmpty) return const [];

    final modelIds = models.map((m) => m.id).toList();
    final placeholders = List.filled(modelIds.length, '?').join(',');
    final variantRows = await db.rawQuery(
      'SELECT * FROM variants WHERE model_id IN ($placeholders) ORDER BY ex_showroom_price_lakh ASC, id ASC',
      modelIds,
    );

    final variantsByModel = <int, List<CatalogVariant>>{};
    for (final vr in variantRows) {
      final v = CatalogVariant.fromMap(vr);
      variantsByModel.putIfAbsent(v.modelId, () => []).add(v);
    }

    final keywordMap = criteria.category == 'bike'
        ? bikeFeatureKeywords
        : carFeatureKeywords;
    const fuelOrder = ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'];

    final results = <FilteredVehicleMatch>[];
    for (final m in models) {
      final allVariants = variantsByModel[m.id] ?? const <CatalogVariant>[];
      if (allVariants.isEmpty) continue;

      final fuelSet = allVariants
          .map((v) => _normalizeFuelBucket(v.fuelType))
          .toSet();
      final distinctFuels = <String>[
        ...fuelOrder.where(fuelSet.contains),
        ...fuelSet.where((f) => !fuelOrder.contains(f)),
      ];

      final modelStdHay = m.standardFeatures.join(' ').toLowerCase();

      final selectedFuels = criteria.effectiveFuels;
      final selectedTransmissions = criteria.effectiveTransmissions;

      final matchingVariants = allVariants.where((v) {
        if (selectedFuels.isNotEmpty &&
            !_matchesAnyFuel(v.fuelType, selectedFuels)) {
          return false;
        }
        if (selectedTransmissions.isNotEmpty &&
            !_matchesAnyTransmission(
              v.transmission,
              selectedTransmissions,
            )) {
          return false;
        }
        if (!_matchesEngineBrackets(v.engineCc, criteria.engineBrackets)) {
          return false;
        }
        if (!_matchesEvRanges(v, m, criteria.evRanges)) {
          return false;
        }
        if (criteria.minBudgetLakh != null &&
            criteria.maxBudgetLakh != null) {
          if (v.exShowroomPriceLakh <= 0 ||
              v.exShowroomPriceLakh < criteria.minBudgetLakh! ||
              v.exShowroomPriceLakh > criteria.maxBudgetLakh!) {
            return false;
          }
        }
        if (criteria.features.isNotEmpty) {
          final buf = StringBuffer()
            ..write(modelStdHay)
            ..write(' ');
          for (final item in v.includedFeatures) {
            final val = (item['value'] ?? '').trim().toLowerCase();
            if (val == 'no' || val == 'not available') continue;
            buf
              ..write((item['name'] ?? '').toLowerCase())
              ..write(' ')
              ..write(val)
              ..write(' ');
          }
          if (v.keyAdditions.isNotEmpty) {
            buf
              ..write(v.keyAdditions.join(' ').toLowerCase())
              ..write(' ');
          }
          if (v.specifications.isNotEmpty) {
            buf
              ..write(jsonEncode(v.specifications).toLowerCase())
              ..write(' ');
          }
          if (v.fullSpecifications.isNotEmpty) {
            buf
              ..write(jsonEncode(v.fullSpecifications).toLowerCase())
              ..write(' ');
          }
          final vHay = buf.toString();
          for (final feat in criteria.features) {
            final keywords = keywordMap[feat] ?? [feat.toLowerCase()];
            if (!keywords.any((kw) => vHay.contains(kw))) {
              return false;
            }
          }
        }
        return true;
      }).toList();

      if (matchingVariants.isEmpty) continue;

      matchingVariants.sort((a, b) {
        final pa =
            a.exShowroomPriceLakh > 0 ? a.exShowroomPriceLakh : 99999.0;
        final pb =
            b.exShowroomPriceLakh > 0 ? b.exShowroomPriceLakh : 99999.0;
        return pa.compareTo(pb);
      });

      results.add(
        FilteredVehicleMatch(
          model: m,
          totalVariantCount: allVariants.length,
          matchingVariantCount: matchingVariants.length,
          bestMatchingVariant: matchingVariants.first,
          distinctVariantFuels: distinctFuels,
          matchedFeatures: criteria.features.toList(),
        ),
      );
    }

    return results;
  }

  Future<int> countFilteredVehicles(VehicleFilterCriteria criteria) async {
    final matches = await filterVehiclesWithFeatures(criteria);
    return matches.length;
  }

  Future<List<CatalogModel>> filterVehicles(
    VehicleFilterCriteria criteria,
  ) async {
    final matches = await filterVehiclesWithFeatures(criteria);
    return matches.map((e) => e.model).toList();
  }

  Future<bool> hasBikeFuel(String fuel) async {
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT 1 FROM models WHERE is_discontinued = 0 AND starting_price_lakh > 0 AND vehicle_category = 'bike' AND LOWER(fuel_types) LIKE ? LIMIT 1",
      ['%${fuel.trim().toLowerCase()}%'],
    );
    return rows.isNotEmpty;
  }

  /// Returns segment-matched and price-proximate related vehicles for [currentModel].
  Future<List<CatalogModel>> getRelatedVehicles(
    CatalogModel currentModel, {
    int limit = 8,
  }) async {
    if (limit <= 0) return const [];
    final db = await database;
    final category = currentModel.vehicleCategory;
    final currentPrice = currentModel.startingPriceLakh;
    final bodyType = (currentModel.bodyType ?? '').trim().toLowerCase();

    final results = <CatalogModel>[];
    final pickedSlugs = <String>{currentModel.slug};

    // Tier 1: Same segment (body_type) + price proximity (±35% when price > 0)
    if (bodyType.isNotEmpty &&
        bodyType != 'n/a' &&
        bodyType != 'null') {
      final tier1Rows = currentPrice > 0
          ? await db.rawQuery(
              '''
              SELECT * FROM models
              WHERE vehicle_category = ?
                AND slug != ?
                AND is_discontinued = 0
                AND starting_price_lakh > 0
                AND LOWER(TRIM(body_type)) = ?
                AND starting_price_lakh BETWEEN ? AND ?
              ORDER BY ABS(starting_price_lakh - ?) ASC, popularity_rank ASC, id ASC
              LIMIT ?
              ''',
              [
                category,
                currentModel.slug,
                bodyType,
                currentPrice * 0.65,
                currentPrice * 1.35,
                currentPrice,
                limit,
              ],
            )
          : await db.rawQuery(
              '''
              SELECT * FROM models
              WHERE vehicle_category = ?
                AND slug != ?
                AND is_discontinued = 0
                AND starting_price_lakh > 0
                AND LOWER(TRIM(body_type)) = ?
              ORDER BY popularity_rank ASC, id ASC
              LIMIT ?
              ''',
              [
                category,
                currentModel.slug,
                bodyType,
                limit,
              ],
            );

      for (final row in tier1Rows) {
        final model = CatalogModel.fromMap(row);
        if (pickedSlugs.add(model.slug)) {
          results.add(model);
        }
      }
    }

    // Tier 2: Price-band fallback (±25%) if Tier 1 returned fewer than 4 vehicles
    if (results.length < 4 && results.length < limit && currentPrice > 0) {
      final remaining = limit - results.length;
      final excludePlaceholders =
          List.filled(pickedSlugs.length, '?').join(',');
      final tier2Rows = await db.rawQuery(
        '''
        SELECT * FROM models
        WHERE vehicle_category = ?
          AND slug NOT IN ($excludePlaceholders)
          AND is_discontinued = 0
          AND starting_price_lakh BETWEEN ? AND ?
        ORDER BY ABS(starting_price_lakh - ?) ASC, popularity_rank ASC, id ASC
        LIMIT ?
        ''',
        [
          category,
          ...pickedSlugs,
          currentPrice * 0.75,
          currentPrice * 1.25,
          currentPrice,
          remaining,
        ],
      );

      for (final row in tier2Rows) {
        final model = CatalogModel.fromMap(row);
        if (pickedSlugs.add(model.slug)) {
          results.add(model);
        }
      }
    }

    return results;
  }

  /// Returns daily auto-rotated rival pairs for [category] ('car' or 'bike').
  Future<List<VehicleComparisonPair>> getDailyComparisonPairs({
    required String category,
    int limit = 10,
  }) async {
    if (limit <= 0) return const [];
    final db = await database;
    final normalizedCat = category == 'bike' ? 'bike' : 'car';

    final rows = await db.rawQuery(
      '''
      SELECT * FROM models
      WHERE is_discontinued = 0
        AND vehicle_category = ?
        AND starting_price_lakh > 0
      ORDER BY popularity_rank ASC, id ASC
      LIMIT 80
      ''',
      [normalizedCat],
    );

    final models = rows.map(CatalogModel.fromMap).toList();
    if (models.length < 2) return const [];

    final validPairs = <({
      CatalogModel left,
      CatalogModel right,
      int rankSum,
      double priceDiff,
    })>[];
    final seenUnordered = <String>{};

    for (var i = 0; i < models.length; i++) {
      final a = models[i];
      final bodyA = (a.bodyType ?? '').trim().toLowerCase();
      final brandA = a.brand.trim().toLowerCase();
      if (bodyA.isEmpty || bodyA == 'n/a' || bodyA == 'null') continue;

      for (var j = i + 1; j < models.length; j++) {
        final b = models[j];
        if (a.slug == b.slug) continue;
        final brandB = b.brand.trim().toLowerCase();
        if (brandA == brandB) continue;

        final bodyB = (b.bodyType ?? '').trim().toLowerCase();
        if (bodyB.isEmpty || bodyB != bodyA) continue;

        final minP = a.startingPriceLakh * 0.70;
        final maxP = a.startingPriceLakh * 1.30;
        if (b.startingPriceLakh < minP || b.startingPriceLakh > maxP) continue;

        final pairKey = a.slug.compareTo(b.slug) < 0
            ? '${a.slug}|${b.slug}'
            : '${b.slug}|${a.slug}';
        if (!seenUnordered.add(pairKey)) continue;

        validPairs.add((
          left: a,
          right: b,
          rankSum: a.popularityRank + b.popularityRank,
          priceDiff: (a.startingPriceLakh - b.startingPriceLakh).abs(),
        ));
      }
    }

    if (validPairs.isEmpty) return const [];

    validPairs.sort((p1, p2) {
      final rCmp = p1.rankSum.compareTo(p2.rankSum);
      if (rCmp != 0) return rCmp;
      return p1.priceDiff.compareTo(p2.priceDiff);
    });

    final now = DateTime.now();
    final daySeed = now.year * 10000 + now.month * 100 + now.day;
    final n = validPairs.length;
    final startOffset = daySeed % n;

    // Pick a stride coprime with n so daily rotation visits distinct pairs
    var stride = (daySeed % 5) + 1;
    while (stride > 1 && _gcd(stride, n) != 1) {
      stride++;
    }

    final rotated = <VehicleComparisonPair>[];
    for (var k = 0; k < n; k++) {
      final idx = (startOffset + k * stride) % n;
      final p = validPairs[idx];
      rotated.add(VehicleComparisonPair(left: p.left, right: p.right));
    }

    // Avoid repeating the exact same model across consecutive cards when possible
    final picked = <VehicleComparisonPair>[];
    final pickedIndices = <int>{};
    String? prevLeft;
    String? prevRight;

    for (var i = 0; i < rotated.length && picked.length < limit; i++) {
      final candidate = rotated[i];
      if (candidate.left.slug == prevLeft ||
          candidate.left.slug == prevRight ||
          candidate.right.slug == prevLeft ||
          candidate.right.slug == prevRight) {
        continue;
      }
      picked.add(candidate);
      pickedIndices.add(i);
      prevLeft = candidate.left.slug;
      prevRight = candidate.right.slug;
    }

    if (picked.length < limit) {
      for (var i = 0; i < rotated.length && picked.length < limit; i++) {
        if (pickedIndices.contains(i)) continue;
        picked.add(rotated[i]);
      }
    }

    return picked;
  }

  int _gcd(int a, int b) {
    while (b != 0) {
      final t = a % b;
      a = b;
      b = t;
    }
    return a;
  }
}

({List<CatalogModel> models, List<CatalogVariant> variants, List<CatalogBrand> brands})
    _parseCompressedCatalogSeed(Uint8List gzBytes) {
  final decoded = utf8.decode(gzip.decode(gzBytes));
  final payload = jsonDecode(decoded) as Map<String, dynamic>;
  return (
    models: (payload['models'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => CatalogModel.fromMap(Map<String, dynamic>.from(m)))
        .toList(),
    variants: (payload['variants'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((v) => CatalogVariant.fromMap(Map<String, dynamic>.from(v)))
        .toList(),
    brands: (payload['brands'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((b) => CatalogBrand.fromMap(Map<String, dynamic>.from(b)))
        .toList(),
  );
}

({bool success, List<CatalogModel> models, List<CatalogVariant> variants, List<CatalogBrand> brands})
    _parseCatalogSyncJson(String body) {
  final jsonMap = jsonDecode(body) as Map<String, dynamic>;
  if (jsonMap['success'] != true) {
    return (
      success: false,
      models: const <CatalogModel>[],
      variants: const <CatalogVariant>[],
      brands: const <CatalogBrand>[],
    );
  }
  return (
    success: true,
    models: (jsonMap['models'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => CatalogModel.fromMap(Map<String, dynamic>.from(m)))
        .toList(),
    variants: (jsonMap['variants'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((v) => CatalogVariant.fromMap(Map<String, dynamic>.from(v)))
        .toList(),
    brands: (jsonMap['brands'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((b) => CatalogBrand.fromMap(Map<String, dynamic>.from(b)))
        .toList(),
  );
}

CatalogModelDetail? _parseModelDetailJson(String body) {
  final jsonMap = jsonDecode(body) as Map<String, dynamic>;
  if (jsonMap['success'] != true || jsonMap['model'] is! Map) return null;
  final model = CatalogModel.fromMap(
    Map<String, dynamic>.from(jsonMap['model'] as Map),
  );
  final variants = (jsonMap['variants'] as List<dynamic>? ?? const [])
      .whereType<Map>()
      .map((v) => CatalogVariant.fromMap(Map<String, dynamic>.from(v)))
      .toList();
  return CatalogModelDetail(model: model, variants: variants);
}

class ResolvedVehicleEfficiency {
  final double efficiency;
  final bool fromCatalog;
  final CatalogModel? matchedModel;
  final CatalogVariant? matchedVariant;
  final String? resolvedImageUrl;

  const ResolvedVehicleEfficiency({
    required this.efficiency,
    required this.fromCatalog,
    this.matchedModel,
    this.matchedVariant,
    this.resolvedImageUrl,
  });
}

extension CatalogEfficiencyResolver on CatalogDbService {
  static const Set<String> _trimStripTokens = {
    'smart',
    'hybrid',
    'hyb',
    'shvs',
    'mild',
    'strong',
    'turbo',
    'tgdi',
    'tsi',
    'tdi',
    'crdi',
    'ddis',
    'revotron',
    'revotorq',
    'ijet',
    'vvt',
    'ivtec',
    'dualjet',
    'scng',
    'cng',
    'ev',
    'electric',
    'max',
    'pro',
    'plus',
    'dark',
    'kaziranga',
    'red',
    'knight',
    'edition',
    'tour',
    'obs',
    'std',
    'dlx',
    'abs',
    'bs4',
    'bs6',
    'phase',
    'amt',
    'cvt',
    'dct',
    'dca',
    'ivt',
    'dsg',
    'at',
    'mt',
    'awd',
    '4wd',
    '2wd',
    'fwd',
    'rwd',
    '4x4',
    '4x2',
    'ldi',
    'vdi',
    'zdi',
    'lxi',
    'vxi',
    'zxi',
    'ax7t',
    'ax7l',
    'ax7',
    'ax5',
    'ax3',
    'ax',
    'mx',
    'sx',
    'ex',
    'lx',
    'vx',
    'zx',
    'xz',
    'xm',
    'xt',
    'xe',
    'rxz',
    'rxt',
    'rxl',
    'diesel',
    'petrol',
    '6str',
    '7str',
  };

  static const List<String> _suvKeywords = [
    'xuv',
    'scorpio',
    'thar',
    'bolero',
    'safari',
    'harrier',
    'fortuner',
    'innova',
    'crysta',
    'hycross',
    'hector',
    'alcazar',
    'meridian',
    'endeavour',
    'gloster',
    'awd',
    '4x4',
  ];

  static String normalizeFuelCategory(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('electric') || lower.contains('kwh') || lower == 'ev') {
      return 'Electric';
    }
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('diesel')) return 'Diesel';
    return 'Petrol';
  }

  static double smartBaselineEfficiency({
    required String vehicleCategory,
    required String fuelType,
    String? modelName,
  }) {
    final fuel = normalizeFuelCategory(fuelType);
    if (vehicleCategory == 'bike') {
      switch (fuel) {
        case 'Electric':
          return 32.0;
        case 'CNG':
          return 65.0;
        default:
          return 48.0;
      }
    }

    final lowerName = (modelName ?? '').toLowerCase();
    final isLargeSuv = _suvKeywords.any((kw) => lowerName.contains(kw));
    if (isLargeSuv) {
      switch (fuel) {
        case 'Diesel':
          return 15.5;
        case 'CNG':
          return 19.0;
        case 'Hybrid':
          return 21.0;
        case 'Electric':
          return 6.2;
        case 'Petrol':
        default:
          return 13.5;
      }
    }

    switch (fuel) {
      case 'Diesel':
        return 22.0;
      case 'CNG':
        return 26.5;
      case 'Hybrid':
        return 25.0;
      case 'Electric':
        return 7.0;
      case 'Petrol':
      default:
        return 18.5;
    }
  }

  static double? extractCatalogEfficiency(
    CatalogModel model,
    CatalogVariant? variant,
    String fuelType,
  ) {
    final fuel = normalizeFuelCategory(fuelType);
    if (fuel == 'Electric') {
      if (variant != null) {
        final allSpecs = {
          ...variant.specifications,
          ...variant.fullSpecifications,
        };
        double? rangeKm;
        double? batteryKwh;
        for (final entry in allSpecs.entries) {
          final k = entry.key.toLowerCase();
          final numMatch =
              RegExp(r'(\d+(?:\.\d+)?)').firstMatch(entry.value.toString());
          final numVal =
              numMatch != null ? double.tryParse(numMatch.group(1)!) : null;
          if (numVal == null || numVal <= 0) continue;
          if (k.contains('range') && rangeKm == null) {
            rangeKm = numVal;
          } else if (k.contains('battery') && batteryKwh == null) {
            batteryKwh = numVal;
          }
        }
        if (rangeKm != null && batteryKwh != null && batteryKwh > 0) {
          return double.parse(
            (rangeKm / batteryKwh).clamp(3.0, 60.0).toStringAsFixed(1),
          );
        }
      }
      return null;
    }

    double? parseNum(String? s) {
      if (s == null || s.trim().isEmpty) return null;
      final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(s);
      if (m == null) return null;
      final val = double.tryParse(m.group(1)!);
      return (val != null && val > 0) ? val : null;
    }

    final fromVariantDisplay = parseNum(variant?.mileageDisplay);
    if (fromVariantDisplay != null) return fromVariantDisplay;

    if (variant != null) {
      final allSpecs = {
        ...variant.specifications,
        ...variant.fullSpecifications,
      };
      for (final entry in allSpecs.entries) {
        if (entry.key.toLowerCase().contains('mileage')) {
          final v = parseNum(entry.value.toString());
          if (v != null) return v;
        }
      }
    }

    if (model.numericMileage > 0) return model.numericMileage;
    return null;
  }

  static String? resolveCardImageUrl(CatalogModel? model) {
    if (model == null) return null;
    if (model.cardImageUrl.trim().isNotEmpty) {
      return model.cardImageUrl.trim();
    }
    for (final c in model.colorOptions) {
      final url = (c['image_url'] ?? '').toString().trim();
      if (url.isNotEmpty) return url;
    }
    for (final g in model.galleryImages) {
      final url = (g['image_url'] ?? g['url'] ?? '').toString().trim();
      if (url.isNotEmpty) return url;
    }
    return null;
  }

  static String _normalizeBrandAlias(String rawMake) {
    final trimmed = rawMake.trim();
    final lower = trimmed.toLowerCase();
    if (lower == 'maruti' || lower == 'maruti udyog') {
      return 'Maruti Suzuki';
    }
    if (lower == 'hero vida' ||
        lower == 'vida electric' ||
        lower == 'vida mobility' ||
        lower == 'vida') {
      return 'Vida';
    }
    return trimmed;
  }

  static String _stripNonAlnum(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String _cleanBaseModelForSearch(
    String rawModel, {
    bool map7xoTo700 = false,
  }) {
    final preNormalized = rawModel
        .toLowerCase()
        .replaceAll('s-cng', 'scng')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    final tokens = preNormalized
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => (map7xoTo700 && t == '7xo') ? '700' : t)
        .where((t) => !_trimStripTokens.contains(t))
        .toList();
    return tokens.join(' ').trim();
  }

  Future<CatalogModel?> _findStrictModelMatch({
    required String cleanMake,
    required String cleanModel,
    String? category,
  }) async {
    final coreJoined = _stripNonAlnum(cleanModel);
    if (coreJoined.isEmpty) return null;

    final makeJoined = _stripNonAlnum(cleanMake);
    final candidates = <CatalogModel>[];

    void addUnique(List<CatalogModel> list) {
      for (final m in list) {
        if (!candidates.any((e) => e.id == m.id)) {
          candidates.add(m);
        }
      }
    }

    final combinedQuery = '$cleanMake $cleanModel'.trim();
    if (combinedQuery.isNotEmpty) {
      addUnique(
        await searchModels(
          query: combinedQuery,
          category: category,
          limit: 25,
          includeZeroPrice: true,
        ),
      );
    }
    if (cleanModel.isNotEmpty) {
      addUnique(
        await searchModels(
          query: cleanModel,
          category: category,
          limit: 25,
          includeZeroPrice: true,
        ),
      );
    }
    if (cleanMake.isNotEmpty) {
      addUnique(
        await searchModels(
          query: cleanMake,
          category: category,
          limit: 120,
          includeZeroPrice: true,
        ),
      );
    }

    // Progressive LIKE '%tok1%tok2%' query across all cars & bikes (active + discontinued)
    final likeTokens = '$cleanMake $cleanModel'
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();
    if (likeTokens.isNotEmpty) {
      final db = await database;
      final pattern = '%${likeTokens.join('%')}%';
      final rows = await db.rawQuery(
        "SELECT * FROM models WHERE LOWER(brand || ' ' || model_name) LIKE ? "
        '${category == 'car' || category == 'bike' ? 'AND vehicle_category = ? ' : ''}'
        'ORDER BY (CASE WHEN TRIM(card_image_url) != "" THEN 0 ELSE 1 END) ASC, is_discontinued ASC, popularity_rank ASC, id ASC LIMIT 25',
        [
          pattern,
          if (category == 'car' || category == 'bike') category,
        ],
      );
      addUnique(rows.map(CatalogModel.fromMap).toList());
    }

    // Filter to matching brand when brand is known (unless model already contains brand)
    final brandFiltered = candidates.where((m) {
      if (makeJoined.isEmpty) return true;
      final rowBrandJoined = _stripNonAlnum(m.brand);
      final rowFullJoined = _stripNonAlnum('${m.brand} ${m.modelName}');
      return rowBrandJoined == makeJoined ||
          rowBrandJoined.contains(makeJoined) ||
          makeJoined.contains(rowBrandJoined) ||
          coreJoined.contains(rowBrandJoined) ||
          rowFullJoined.contains('$makeJoined$coreJoined');
    }).toList();

    final pool = brandFiltered.isNotEmpty ? brandFiltered : candidates;

    // Longest-model-name token matching within the matched brand
    CatalogModel? best;
    int bestScore = -1;
    for (final m in pool) {
      final rowModelJoined = _stripNonAlnum(m.modelName);
      final rowBrandModelJoined = _stripNonAlnum('${m.brand} ${m.modelName}');
      final rowSlugJoined = _stripNonAlnum(m.slug);
      if (rowModelJoined.length < 2) continue;

      int score = -1;
      if (rowModelJoined == coreJoined || rowBrandModelJoined == coreJoined) {
        score = 10000 + rowModelJoined.length;
      } else if (rowModelJoined.length >= 2 &&
          coreJoined.contains(rowModelJoined)) {
        score = 5000 + rowModelJoined.length;
      } else if (coreJoined.length >= 2 &&
          (rowModelJoined.contains(coreJoined) ||
              rowBrandModelJoined.contains(coreJoined) ||
              rowSlugJoined.contains(coreJoined))) {
        score = 2000 + coreJoined.length;
      }
      if (score < 0) continue;

      if (!m.isDiscontinued) score += 200;
      if (m.colorOptions.isNotEmpty) score += 100;
      if (m.cardImageUrl.trim().isNotEmpty) score += 50;

      if (score > bestScore) {
        bestScore = score;
        best = m;
      }
    }
    return best;
  }

  Future<ResolvedVehicleEfficiency> resolveEfficiencyForLookup({
    required String make,
    required String model,
    required String fuelType,
    required bool isTwoWheeler,
  }) async {
    final detectedFuel = normalizeFuelCategory(fuelType);
    final preferredCategory = isTwoWheeler ? 'bike' : 'car';
    final cleanMake = _normalizeBrandAlias(make);
    final exactModel = model
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final cleanModel = _cleanBaseModelForSearch(model);
    final rawModelTokens = model
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    // 1. Exact normalized match on brand+model or model (preferred category, then all categories)
    CatalogModel? matched = await _findStrictModelMatch(
      cleanMake: cleanMake,
      cleanModel: exactModel,
      category: preferredCategory,
    );
    matched ??= await _findStrictModelMatch(
      cleanMake: cleanMake,
      cleanModel: exactModel,
      category: null,
    );

    // 2. Stripped base model match (preferred category, then all cars & bikes including discontinued)
    matched ??= await _findStrictModelMatch(
      cleanMake: cleanMake,
      cleanModel: cleanModel,
      category: preferredCategory,
    );
    matched ??= await _findStrictModelMatch(
      cleanMake: cleanMake,
      cleanModel: cleanModel,
      category: null,
    );

    // Fallback for XUV 7XO -> XUV700 ONLY if no XUV 7XO model exists in DB
    if (matched == null && cleanModel.toLowerCase().contains('7xo')) {
      final fallbackModel =
          _cleanBaseModelForSearch(model, map7xoTo700: true);
      matched = await _findStrictModelMatch(
        cleanMake: cleanMake,
        cleanModel: fallbackModel,
        category: null,
      );
    }

    // 3. Fallback for Hero MotoCorp -> VIDA (e.g. maker "HERO MOTOCORP LTD", model "VIDA V1 PRO")
    if (matched == null &&
        (cleanModel.toLowerCase().contains('vida') ||
            cleanMake.toLowerCase().contains('hero'))) {
      final vidaStripped = cleanModel
          .toLowerCase()
          .replaceAll(RegExp(r'\bvida\b'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (vidaStripped.isNotEmpty) {
        matched = await _findStrictModelMatch(
          cleanMake: 'VIDA',
          cleanModel: vidaStripped,
          category: null,
        );
      }
    }

    // Fallback for Vida (e.g. Hero MotoCorp / Hero catalog entries)
    if (matched == null && cleanMake.toLowerCase() == 'vida') {
      for (final altMake in const ['Hero MotoCorp', 'Hero']) {
        matched = await _findStrictModelMatch(
          cleanMake: altMake,
          cleanModel: 'Vida $cleanModel',
          category: null,
        );
        matched ??= await _findStrictModelMatch(
          cleanMake: altMake,
          cleanModel: cleanModel,
          category: null,
        );
        if (matched != null) break;
      }
    }

    if (matched != null) {
      debugPrint(
        'CatalogDbService match for "$make $model": '
        '${matched.brand} ${matched.modelName} '
        '(category=${matched.vehicleCategory}, '
        'is_discontinued=${matched.isDiscontinued}, '
        'card_image_url=${matched.cardImageUrl})',
      );
    }

    if (matched != null) {
      final detail = await getModelDetail(matched.slug);
      final variants = detail?.variants ?? const <CatalogVariant>[];
      CatalogVariant? bestVariant;
      if (variants.isNotEmpty) {
        final fuelMatches = variants
            .where((v) => normalizeFuelCategory(v.fuelType) == detectedFuel)
            .toList();
        final pool = fuelMatches.isNotEmpty ? fuelMatches : variants;
        bestVariant = pool.firstWhere(
          (v) => rawModelTokens.any(
            (tok) =>
                tok.length >= 2 && v.variantName.toLowerCase().contains(tok),
          ),
          orElse: () => pool.first,
        );
      }

      final imageUrl = resolveCardImageUrl(matched);
      final extracted = extractCatalogEfficiency(
        matched,
        bestVariant,
        detectedFuel,
      );
      if (extracted != null && extracted > 0) {
        return ResolvedVehicleEfficiency(
          efficiency: extracted,
          fromCatalog: true,
          matchedModel: matched,
          matchedVariant: bestVariant,
          resolvedImageUrl: imageUrl,
        );
      }
      return ResolvedVehicleEfficiency(
        efficiency: smartBaselineEfficiency(
          vehicleCategory: matched.vehicleCategory,
          fuelType: detectedFuel,
          modelName: '${matched.brand} ${matched.modelName}',
        ),
        fromCatalog: false,
        matchedModel: matched,
        matchedVariant: bestVariant,
        resolvedImageUrl: imageUrl,
      );
    }

    return ResolvedVehicleEfficiency(
      efficiency: smartBaselineEfficiency(
        vehicleCategory: preferredCategory,
        fuelType: detectedFuel,
        modelName: '$cleanMake $model',
      ),
      fromCatalog: false,
      resolvedImageUrl: null,
    );
  }
}
