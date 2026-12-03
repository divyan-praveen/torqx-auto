import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../config/api_config.dart';
import '../models/catalog_models.dart';

class CatalogDbService {
  CatalogDbService._();
  static final CatalogDbService instance = CatalogDbService._();

  static const String _dbName = 'torqx_auto_catalog.db';
  static const String _seedAssetPath = 'assets/catalog/vehicles_seed.json.gz';

  Database? _db;
  Future<Database>? _initFuture;
  bool _syncInFlight = false;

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
      version: 7,
      onCreate: (db, version) async {
        await _createAllTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 7) {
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
        card_image_url TEXT NOT NULL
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
    final decoded = utf8.decode(gzip.decode(gzBytes));
    final payload = jsonDecode(decoded) as Map<String, dynamic>;

    final rawModels = (payload['models'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => CatalogModel.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    final rawVariants = (payload['variants'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((v) => CatalogVariant.fromMap(Map<String, dynamic>.from(v)))
        .toList();
    final rawBrands = (payload['brands'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((b) => CatalogBrand.fromMap(Map<String, dynamic>.from(b)))
        .toList();

    await _replaceCatalogData(db, rawModels, rawVariants, rawBrands);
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

      final batch = txn.batch();
      for (final model in models) {
        batch.insert(
          'models',
          model.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final variant in variants) {
        batch.insert(
          'variants',
          variant.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final brand in brands) {
        batch.insert(
          'brands',
          brand.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Silent background sync from `/api/catalog/sync` without blocking UI.
  Future<bool> syncFromServer() async {
    if (_syncInFlight) return false;
    _syncInFlight = true;
    try {
      final db = await database;
      final uri = Uri.parse('${ApiConfig.baseUrl}/catalog/sync');
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return false;

      final jsonMap = jsonDecode(response.body) as Map<String, dynamic>;
      if (jsonMap['success'] != true) return false;

      final models = (jsonMap['models'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => CatalogModel.fromMap(Map<String, dynamic>.from(m)))
          .toList();
      final variants = (jsonMap['variants'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((v) => CatalogVariant.fromMap(Map<String, dynamic>.from(v)))
          .toList();
      final brands = (jsonMap['brands'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((b) => CatalogBrand.fromMap(Map<String, dynamic>.from(b)))
          .toList();

      if (models.isEmpty) return false;
      await _replaceCatalogData(db, models, variants, brands);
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
      where: 'vehicle_category = ?',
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

  Future<List<CatalogModel>> searchModels({
    String query = '',
    String? category,
    String? fuel,
    double? maxPrice,
    int limit = 40,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final whereArgs = <Object?>[];

    final q = query.trim();
    if (q.isNotEmpty) {
      whereParts.add('(LOWER(brand) LIKE ? OR LOWER(model_name) LIKE ?)');
      final pattern = '%${q.toLowerCase()}%';
      whereArgs.addAll([pattern, pattern]);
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

    final rows = await db.query(
      'models',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'popularity_rank ASC, id ASC',
      limit: limit,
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

    return CatalogModelDetail(
      model: model,
      variants: variantRows.map(CatalogVariant.fromMap).toList(),
    );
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
    return rows.map(CatalogVariant.fromMap).toList();
  }

  Future<List<CatalogBrand>> getBrands({required String category}) async {
    final db = await database;
    final where = category == 'all' ? null : 'vehicle_category = ?';
    final args = category == 'all' ? null : [category == 'bike' ? 'bike' : 'car'];
    final rows = await db.query(
      'brands',
      where: where,
      whereArgs: args,
      orderBy: 'model_count DESC, brand ASC',
    );
    return rows.map(CatalogBrand.fromMap).toList();
  }

  Future<List<CatalogModel>> getModelsByBrand(
    String brand, {
    String? category,
  }) async {
    final db = await database;
    final whereParts = <String>['LOWER(brand) = ?'];
    final whereArgs = <Object?>[brand.trim().toLowerCase()];
    if (category == 'car' || category == 'bike') {
      whereParts.add('vehicle_category = ?');
      whereArgs.add(category);
    }
    final rows = await db.query(
      'models',
      where: whereParts.join(' AND '),
      whereArgs: whereArgs,
      orderBy: 'popularity_rank ASC, starting_price_lakh ASC',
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
}
