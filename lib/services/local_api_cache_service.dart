import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class LocalApiCacheService {
  LocalApiCacheService._();
  static final LocalApiCacheService instance = LocalApiCacheService._();

  static const String _dbName = 'torqx_cache.db';
  static const String _tableName = 'api_cache';
  static const String _webPrefix = 'torqx_api_cache_';

  Database? _db;

  Future<Database?> _getDb() async {
    if (kIsWeb) return null;
    if (_db != null && _db!.isOpen) return _db;
    final dbDir = await getDatabasesPath();
    final dbPath = '$dbDir/$_dbName';
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS $_tableName (
            cache_key TEXT PRIMARY KEY,
            payload TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          );
        ''');
      },
    );
    return _db;
  }

  Future<String?> getCached(String key) async {
    try {
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        return prefs.getString('$_webPrefix$key');
      }
      final db = await _getDb();
      if (db == null) return null;
      final rows = await db.query(
        _tableName,
        columns: const ['payload'],
        where: 'cache_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final payload = rows.first['payload'];
      return payload is String ? payload : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> putCached(String key, String jsonPayload) async {
    try {
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_webPrefix$key', jsonPayload);
        return;
      }
      final db = await _getDb();
      if (db == null) return;
      await db.insert(
        _tableName,
        {
          'cache_key': key,
          'payload': jsonPayload,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<void> invalidatePrefix(String prefix) async {
    try {
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        final fullPrefix = '$_webPrefix$prefix';
        final keys = prefs.getKeys().where((k) => k.startsWith(fullPrefix)).toList();
        for (final k in keys) {
          await prefs.remove(k);
        }
        return;
      }
      final db = await _getDb();
      if (db == null) return;
      await db.delete(
        _tableName,
        where: 'cache_key LIKE ?',
        whereArgs: ['$prefix%'],
      );
    } catch (_) {}
  }

  Future<void> clearUserCache() async {
    const userPrefixes = [
      'dealer_portal_',
      'my_listings_',
      'chats_inbox_',
      'chat_thread_',
      'user_profile_',
      'active_visits_',
    ];
    for (final prefix in userPrefixes) {
      await invalidatePrefix(prefix);
    }
  }
}
