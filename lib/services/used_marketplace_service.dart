import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/used_marketplace_models.dart';
import 'auth_service.dart';
import 'local_api_cache_service.dart';

typedef MyDealershipBundle = ({
  DealerProfile? dealer,
  List<DealerBranch> branches,
  List<DealerBranch> managedBranches,
});

class UsedMarketplaceService {
  UsedMarketplaceService._();
  static final UsedMarketplaceService instance = UsedMarketplaceService._();

  static MyDealershipBundle? cachedMyDealership;
  static MyDealershipBundle? get instantMyDealership => cachedMyDealership;
  static List<DealerProfile> get instantMyDealers =>
      cachedMyDealership?.dealer != null ? [cachedMyDealership!.dealer!] : const [];

  static void clearMyDealershipCache() {
    cachedMyDealership = null;
  }

  static const Duration _cacheTtl = Duration(seconds: 30);
  final Map<String, _CachedListings> _listingsCache = {};
  _CachedListings? _myListingsCache;

  void invalidateListingsCache() {
    _listingsCache.clear();
    _myListingsCache = null;
    LocalApiCacheService.instance.invalidatePrefix('my_listings_');
    LocalApiCacheService.instance.invalidatePrefix('used_feed_');
    LocalApiCacheService.instance.invalidatePrefix('dealer_portal_');
  }

  String _diskFeedKey(String? category) {
    final normalized = (category == 'bike') ? 'bike' : 'car';
    return 'torqx_used_feed_cache_$normalized';
  }

  List<UsedVehicleListing>? getCachedListingsInMemory({
    String? category,
    String sort = 'newest',
    int page = 1,
  }) {
    final params = <String, String>{
      'sort': sort,
      'page': '$page',
      'limit': '24',
    };
    if (category != null && category != 'all') params['category'] = category;
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-vehicles').replace(queryParameters: params);
    final cached = _listingsCache[uri.toString()];
    if (cached != null && DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
      return cached.items;
    }
    return null;
  }

  Future<List<UsedVehicleListing>> getCachedFeedFromDisk(
    String category, {
    String city = 'All India',
  }) async {
    try {
      final normCat = category == 'bike' ? 'bike' : 'car';
      final normCity = city.trim().isEmpty ? 'All India' : city.trim();
      final sqliteRaw = await LocalApiCacheService.instance
          .getCached('used_feed_${normCat}_$normCity');
      if (sqliteRaw != null && sqliteRaw.trim().isNotEmpty) {
        final decoded = jsonDecode(sqliteRaw);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => UsedVehicleListing.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_diskFeedKey(category));
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => UsedVehicleListing.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<UsedVehicleListing>> fetchListings({
    String? category,
    String? city,
    String? brand,
    String? fuelType,
    String? transmission,
    String? sellerType,
    int? minPrice,
    int? maxPrice,
    int? maxKm,
    int? minYear,
    String? search,
    double? lat,
    double? lng,
    String? sort,
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final effectiveSort = sort ?? ((lat != null && lng != null) ? 'nearest' : 'newest');
    final params = <String, String>{
      'sort': effectiveSort,
      'page': '$page',
      'limit': '24',
    };
    if (lat != null && lng != null) {
      params['lat'] = lat.toStringAsFixed(6);
      params['lng'] = lng.toStringAsFixed(6);
    }
    if (category != null && category != 'all') params['category'] = category;
    if (city != null && city.isNotEmpty && city != 'All India') params['city'] = city;
    if (brand != null && brand.isNotEmpty) params['brand'] = brand;
    if (fuelType != null && fuelType.isNotEmpty) params['fuel_type'] = fuelType;
    if (transmission != null && transmission.isNotEmpty) params['transmission'] = transmission;
    if (sellerType != null && sellerType != 'all') params['seller_type'] = sellerType;
    if (minPrice != null) params['min_price'] = '$minPrice';
    if (maxPrice != null) params['max_price'] = '$maxPrice';
    if (maxKm != null) params['max_km'] = '$maxKm';
    if (minYear != null) params['min_year'] = '$minYear';
    if (search != null && search.trim().isNotEmpty) params['search'] = search.trim();

    final uri = Uri.parse('${ApiConfig.baseUrl}/used-vehicles').replace(queryParameters: params);
    final cacheKey = uri.toString();
    if (!forceRefresh) {
      final cached = _listingsCache[cacheKey];
      if (cached != null && DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
        return cached.items;
      }
    }

    final res = await _getWithEdgeRetry(
      uri,
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load listings');
    }
    final list = (data['listings'] as List?) ?? [];
    final items = list.map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>)).toList();
    _listingsCache[cacheKey] = _CachedListings(items: items, fetchedAt: DateTime.now());

    final isDefaultFeed = (brand == null || brand.isEmpty) &&
        (fuelType == null || fuelType.isEmpty) &&
        (transmission == null || transmission.isEmpty) &&
        (sellerType == null || sellerType == 'all') &&
        minPrice == null &&
        maxPrice == null &&
        maxKm == null &&
        minYear == null &&
        (search == null || search.trim().isEmpty) &&
        (effectiveSort == 'newest' || effectiveSort == 'nearest') &&
        page == 1;
    if (isDefaultFeed) {
      final normCat = category == 'bike' ? 'bike' : 'car';
      final normCity = (city == null || city.trim().isEmpty) ? 'All India' : city.trim();
      final encoded = jsonEncode(list);
      await LocalApiCacheService.instance.putCached(
        'used_feed_${normCat}_$normCity',
        encoded,
      );
      if (normCity == 'All India') {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_diskFeedKey(category), encoded);
        } catch (_) {}
      }
    }

    return items;
  }

  Future<List<({String brand, int count})>> fetchAvailableUsedBrands({
    String? category,
  }) async {
    final params = <String, String>{};
    if (category != null && category != 'all') {
      params['category'] = category;
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-vehicles/brands')
        .replace(queryParameters: params.isNotEmpty ? params : null);
    final res = await _getWithEdgeRetry(uri);
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load brands');
    }
    final list = (data['brands'] as List?) ?? [];
    return list
        .whereType<Map>()
        .map((e) => (
              brand: (e['brand'] ?? '').toString().trim(),
              count: int.tryParse('${e['count'] ?? 0}') ?? 0,
            ))
        .where((b) => b.brand.isNotEmpty)
        .toList();
  }

  Future<UsedVehicleListing?> getCachedListingDetailFromDisk(int id) async {
    try {
      final raw = await LocalApiCacheService.instance.getCached('used_detail_$id');
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return UsedVehicleListing.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<UsedVehicleListing> fetchListingDetail(int id) async {
    final res = await _getWithEdgeRetry(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id'),
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load listing details');
    }
    final listingMap = data['listing'] as Map<String, dynamic>;
    await LocalApiCacheService.instance.putCached(
      'used_detail_$id',
      jsonEncode(listingMap),
    );
    return UsedVehicleListing.fromJson(listingMap);
  }

  Future<List<UsedVehicleListing>?> getCachedMyListingsFromDisk() async {
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user == null) return null;
      final raw = await LocalApiCacheService.instance
          .getCached('my_listings_${user.id}');
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((e) => UsedVehicleListing.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<UsedVehicleListing>> fetchMyListings({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _myListingsCache;
      if (cached != null && DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
        return cached.items;
      }
    }
    final res = await _getWithEdgeRetry(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/mine'),
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load your listings');
    }
    final list = (data['listings'] as List?) ?? [];
    final items = list.map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>)).toList();
    _myListingsCache = _CachedListings(items: items, fetchedAt: DateTime.now());
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user != null) {
        await LocalApiCacheService.instance.putCached(
          'my_listings_${user.id}',
          jsonEncode(list),
        );
      }
    } catch (_) {}
    return items;
  }

  Future<Map<String, dynamic>?> lookupVehiclePlate(String plate) async {
    final clean = plate.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length < 6) return null;
    final res = await _getWithEdgeRetry(
      Uri.parse('${ApiConfig.baseUrl}/vehicle/$clean'),
    );
    if (res.statusCode != 200) return null;
    final data = _decodeMapResponse(res);
    if (data['success'] == true && data['vehicle'] is Map<String, dynamic>) {
      return data['vehicle'] as Map<String, dynamic>;
    }
    return null;
  }

  static const int _maxCompressedBytes = 250 * 1024; // 250 KB

  Future<Uint8List> _compressToMax250Kb(File file) async {
    final rawBytes = await file.readAsBytes();
    if (kIsWeb || rawBytes.lengthInBytes <= _maxCompressedBytes) {
      return rawBytes;
    }

    for (final quality in const [78, 65, 50, 38]) {
      try {
        final compressed = await FlutterImageCompress.compressWithFile(
          file.absolute.path,
          minWidth: 1280,
          minHeight: 1280,
          quality: quality,
          format: CompressFormat.jpeg,
        );
        if (compressed != null && compressed.isNotEmpty) {
          if (compressed.length <= _maxCompressedBytes || quality == 38) {
            return compressed;
          }
        }
      } catch (_) {
        break;
      }
    }
    return rawBytes;
  }

  Future<void> _warmUpBackend() async {
    try {
      final baseUri = Uri.parse(ApiConfig.baseUrl);
      final healthUri = baseUri.replace(path: '/health', query: null);
      await http
          .get(
            healthUri,
            headers: AuthService.instance.publicHeaders(json: false),
          )
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      // Best-effort warmup; proceed even if /health ping fails
    }
  }

  Future<String> _uploadSinglePhotoWithRetry(
    Uint8List bytes,
    String filename,
    String? token,
  ) async {
    final uploadUri = Uri.parse('${ApiConfig.baseUrl}/used-vehicles/upload-photos');
    for (int attempt = 0; attempt < 2; attempt++) {
      final client = http.Client();
      try {
        final req = http.MultipartRequest('POST', uploadUri);
        req.headers.addAll(AuthService.instance.publicHeaders(json: false));
        req.headers['Connection'] = 'close';
        if (token != null && token.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer $token';
        }
        req.files.add(
          http.MultipartFile.fromBytes('photos', bytes, filename: filename),
        );
        final streamed = await client.send(req).timeout(const Duration(seconds: 45));
        final body = await streamed.stream.bytesToString().timeout(const Duration(seconds: 20));
        final data = _decodeMapResponse(http.Response(body, streamed.statusCode));
        if (data['success'] != true) {
          throw Exception(data['message'] ?? 'Photo upload failed');
        }
        final urls = ((data['urls'] as List?) ?? []).map((e) => e.toString()).toList();
        if (urls.isEmpty) {
          throw Exception('Server did not return an uploaded photo URL.');
        }
        return urls.first;
      } on SocketException catch (e) {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        if (e.message.isEmpty) rethrow;
      } on http.ClientException {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 800));
      } on TimeoutException {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 800));
      } finally {
        client.close();
      }
    }
    throw Exception('Photo upload failed after retry.');
  }

  Future<List<String>> uploadPhotos(
    List<File> files, {
    void Function(int current, int total)? onProgress,
  }) async {
    final limited = files.take(8).toList();
    if (limited.isEmpty) return const [];

    await _warmUpBackend();
    final token = await AuthService.instance.getToken();
    final uploadedUrls = <String>[];

    for (int i = 0; i < limited.length; i++) {
      onProgress?.call(i + 1, limited.length);
      final bytes = await _compressToMax250Kb(limited[i]);
      final url = await _uploadSinglePhotoWithRetry(
        bytes,
        'vehicle_${DateTime.now().millisecondsSinceEpoch}_${i + 1}.jpg',
        token,
      );
      uploadedUrls.add(url);
    }
    return uploadedUrls;
  }

  bool _isHtmlBody(String trimmed) {
    final lower = trimmed.toLowerCase();
    return lower.startsWith('<!doctype') ||
        lower.startsWith('<html') ||
        trimmed.startsWith('<');
  }

  bool _shouldRetryEdgeResponse(http.Response res) {
    final trimmed = res.body.trim();
    return trimmed.isEmpty ||
        _isHtmlBody(trimmed) ||
        res.statusCode == 403 ||
        res.statusCode == 502 ||
        res.statusCode == 503 ||
        res.statusCode == 504;
  }

  Future<http.Response> _getWithEdgeRetry(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    const networkErrorMessage =
        'Unable to connect to the server. Please check your internet connection and try again.';
    final effectiveHeaders = <String, String>{
      'Accept': 'application/json',
      ...(headers ?? AuthService.instance.publicHeaders(json: false)),
    };
    const retryDelays = [
      Duration(milliseconds: 1500),
      Duration(milliseconds: 3500),
      Duration(milliseconds: 6000),
    ];

    http.Response? lastResponse;
    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      try {
        final res = await http
            .get(uri, headers: effectiveHeaders)
            .timeout(const Duration(seconds: 25));
        lastResponse = res;
        if (!_shouldRetryEdgeResponse(res)) {
          return res;
        }
      } on TimeoutException {
        if (attempt == retryDelays.length) {
          throw Exception('Server is waking up. Please try again in a moment.');
        }
      } on http.ClientException {
        if (attempt == retryDelays.length) {
          throw Exception(networkErrorMessage);
        }
      } on SocketException {
        if (attempt == retryDelays.length) {
          throw Exception(networkErrorMessage);
        }
      }

      if (attempt < retryDelays.length) {
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }

    return lastResponse!;
  }

  dynamic _safeDecodeJson(http.Response res) {
    final trimmed = res.body.trim();
    if (trimmed.isEmpty) {
      throw Exception('Server is waking up. Please tap Retry in a moment.');
    }
    if (_isHtmlBody(trimmed)) {
      throw Exception(
        'Temporary network verification from server. Please tap Retry.',
      );
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw Exception('Invalid server response. Please tap Retry.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (decoded is Map) {
        final msg = decoded['message'] ?? decoded['error'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          throw Exception(msg.toString());
        }
      }
      throw Exception('Request failed (${res.statusCode}). Please try again.');
    }
    return decoded;
  }

  Map<String, dynamic> _decodeMapResponse(http.Response res) {
    final decoded = _safeDecodeJson(res);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw Exception('Unexpected server response (HTTP ${res.statusCode}).');
  }

  Future<UsedVehicleListing> createListing(Map<String, dynamic> payload) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/used-vehicles'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 45));
    final data = _decodeMapResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to publish listing');
    }
    invalidateListingsCache();
    return UsedVehicleListing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<UsedVehicleListing> updateListing(int id, Map<String, dynamic> payload) async {
    final res = await http
        .put(
          Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 45));
    final data = _decodeMapResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update listing');
    }
    invalidateListingsCache();
    return UsedVehicleListing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<void> renewListing(int id) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id/renew'),
          headers: await AuthService.instance.authHeaders(),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to renew listing');
    }
    invalidateListingsCache();
  }

  Future<void> updateListingStatus(int id, String status, {String? soldVia}) async {
    final res = await http
        .put(
          Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id/status'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode({
            'status': status,
            'sold_via': ?soldVia,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update status');
    }
    invalidateListingsCache();
  }

  // ── Dealerships & Multi-Branch ──

  String _myDealersDiskKey(int? userId) => 'torqx_my_dealers_cache_${userId ?? 0}';

  MyDealershipBundle _parseDealershipBundle(Map<String, dynamic> data) {
    final dealer = data['dealer'] != null
        ? DealerProfile.fromJson(data['dealer'] as Map<String, dynamic>)
        : null;
    final branches = ((data['branches'] as List?) ?? [])
        .map((e) => DealerBranch.fromJson(e as Map<String, dynamic>))
        .toList();
    final managed = ((data['managed_branches'] as List?) ?? [])
        .map((e) => DealerBranch.fromJson(e as Map<String, dynamic>))
        .toList();
    return (dealer: dealer, branches: branches, managedBranches: managed);
  }

  Future<MyDealershipBundle?> getCachedMyDealershipFromDisk() async {
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user == null) return null;
      final sqliteRaw = await LocalApiCacheService.instance
          .getCached('dealer_portal_${user.id}');
      if (sqliteRaw != null && sqliteRaw.trim().isNotEmpty) {
        final decoded = jsonDecode(sqliteRaw);
        if (decoded is Map<String, dynamic>) {
          final bundle = _parseDealershipBundle(decoded);
          cachedMyDealership = bundle;
          return bundle;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_myDealersDiskKey(user.id));
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final bundle = _parseDealershipBundle(decoded);
      cachedMyDealership = bundle;
      return bundle;
    } catch (_) {
      return null;
    }
  }

  Future<MyDealershipBundle> fetchMyDealership() async {
    final res = await _getWithEdgeRetry(
      Uri.parse('${ApiConfig.baseUrl}/dealers/mine'),
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load dealership');
    }
    final bundle = _parseDealershipBundle(data);
    cachedMyDealership = bundle;
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user != null) {
        await LocalApiCacheService.instance.putCached(
          'dealer_portal_${user.id}',
          jsonEncode(data),
        );
      }
    } catch (_) {}
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _myDealersDiskKey(user.id),
          jsonEncode({
            'dealer': data['dealer'],
            'branches': data['branches'],
            'managed_branches': data['managed_branches'],
          }),
        );
      }
    } catch (_) {}
    return bundle;
  }

  Future<void> registerDealership(Map<String, dynamic> payload) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/dealers/register'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to register dealership');
    }
    try {
      await fetchMyDealership();
    } catch (_) {}
  }

  Future<void> updateDealership(int dealerId, Map<String, dynamic> payload) async {
    final res = await http
        .put(
          Uri.parse('${ApiConfig.baseUrl}/dealers/$dealerId'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update dealership');
    }
    invalidateListingsCache();
    try {
      await fetchMyDealership();
    } catch (_) {}
  }

  Future<String> uploadDealerLogo(Uint8List bytes, String filename) async {
    final token = await AuthService.instance.getToken();
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/dealers/logo'),
    );
    req.headers.addAll(AuthService.instance.publicHeaders(json: false));
    if (token != null && token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    req.files.add(
      http.MultipartFile.fromBytes('logo', bytes, filename: filename),
    );
    final streamed = await req.send().timeout(const Duration(seconds: 45));
    final body = await streamed.stream.bytesToString().timeout(const Duration(seconds: 20));
    final data = _decodeMapResponse(http.Response(body, streamed.statusCode));
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to upload dealership logo');
    }
    final url = (data['logo_url'] ?? '').toString();
    if (url.isEmpty) {
      throw Exception('Server did not return a logo URL.');
    }
    return url;
  }

  Future<({String gstin, String legalName, String tradeName, String address, String status})>
      verifyGstin(String gstin) async {
    final clean = gstin.trim().toUpperCase();
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/gstin/verify'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode({'gstin': clean}),
        )
        .timeout(const Duration(seconds: 25));
    final data = _decodeMapResponse(res);
    if (data['success'] != true || data['valid'] != true) {
      throw Exception(data['message'] ?? 'GSTIN not found or invalid');
    }
    return (
      gstin: (data['gstin'] ?? clean).toString(),
      legalName: (data['legalName'] ?? '').toString(),
      tradeName: (data['tradeName'] ?? '').toString(),
      address: (data['address'] ?? '').toString(),
      status: (data['status'] ?? '').toString(),
    );
  }

  Future<void> saveBranch({int? branchId, required Map<String, dynamic> payload}) async {
    final uri = branchId != null
        ? Uri.parse('${ApiConfig.baseUrl}/dealers/branches/$branchId')
        : Uri.parse('${ApiConfig.baseUrl}/dealers/branches');
    final headers = await AuthService.instance.authHeaders();
    final res = branchId != null
        ? await http
            .put(uri, headers: headers, body: jsonEncode(payload))
            .timeout(const Duration(seconds: 30))
        : await http
            .post(uri, headers: headers, body: jsonEncode(payload))
            .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to save branch');
    }
    try {
      await fetchMyDealership();
    } catch (_) {}
  }

  Future<({DealerProfile dealer, List<DealerBranch> branches, List<UsedVehicleListing> listings})?>
      getCachedDealerStorefrontFromDisk(int dealerId) async {
    try {
      final raw = await LocalApiCacheService.instance
          .getCached('dealer_storefront_$dealerId');
      if (raw == null || raw.trim().isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return null;
      return (
        dealer: DealerProfile.fromJson(data['dealer'] as Map<String, dynamic>),
        branches: ((data['branches'] as List?) ?? [])
            .map((e) => DealerBranch.fromJson(e as Map<String, dynamic>))
            .toList(),
        listings: ((data['listings'] as List?) ?? [])
            .map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<({DealerProfile dealer, List<DealerBranch> branches, List<UsedVehicleListing> listings})>
      fetchDealerStorefront(int dealerId, {int? branchId}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/dealers/$dealerId/storefront').replace(
      queryParameters: branchId != null ? {'branch_id': '$branchId'} : null,
    );
    final res = await _getWithEdgeRetry(uri);
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load storefront');
    }
    if (branchId == null) {
      await LocalApiCacheService.instance.putCached(
        'dealer_storefront_$dealerId',
        jsonEncode(data),
      );
    }
    return (
      dealer: DealerProfile.fromJson(data['dealer'] as Map<String, dynamic>),
      branches: ((data['branches'] as List?) ?? [])
          .map((e) => DealerBranch.fromJson(e as Map<String, dynamic>))
          .toList(),
      listings: ((data['listings'] as List?) ?? [])
          .map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  // ── In-App Chat ──

  Future<int> startChat(int listingId, {String? initialMessage}) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/used-chats/start'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode({
            'listing_id': listingId,
            if (initialMessage != null && initialMessage.trim().isNotEmpty)
              'initial_message': initialMessage.trim(),
          }),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to start chat');
    }
    return int.tryParse('${data['chat']?['id'] ?? ''}') ?? 0;
  }

  Future<({List<UsedChatThread> buying, List<UsedChatThread> selling})?>
      getCachedChatsFromDisk() async {
    try {
      final user = AuthService.instance.currentUserNotifier.value ??
          await AuthService.instance.getUser();
      if (user == null) return null;
      final raw = await LocalApiCacheService.instance
          .getCached('chats_inbox_${user.id}');
      if (raw == null || raw.trim().isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return null;
      return (
        buying: ((data['buying'] as List?) ?? [])
            .map((e) => UsedChatThread.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        selling: ((data['selling'] as List?) ?? [])
            .map((e) => UsedChatThread.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<({List<UsedChatThread> buying, List<UsedChatThread> selling})> fetchChats({
    int? branchId,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-chats').replace(
      queryParameters: branchId != null ? {'branch_id': '$branchId'} : null,
    );
    final res = await _getWithEdgeRetry(
      uri,
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load chats');
    }
    if (branchId == null) {
      try {
        final user = AuthService.instance.currentUserNotifier.value ??
            await AuthService.instance.getUser();
        if (user != null) {
          await LocalApiCacheService.instance.putCached(
            'chats_inbox_${user.id}',
            jsonEncode(data),
          );
        }
      } catch (_) {}
    }
    return (
      buying: ((data['buying'] as List?) ?? [])
          .map((e) => UsedChatThread.fromJson(e as Map<String, dynamic>))
          .toList(),
      selling: ((data['selling'] as List?) ?? [])
          .map((e) => UsedChatThread.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<List<UsedChatMessage>?> getCachedChatMessagesFromDisk(int chatId) async {
    try {
      final raw = await LocalApiCacheService.instance
          .getCached('chat_thread_$chatId');
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((e) => UsedChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<UsedChatMessage>> fetchChatMessages(int chatId, {int afterId = 0}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/messages')
        .replace(queryParameters: {'after_id': '$afterId'});
    final res = await _getWithEdgeRetry(
      uri,
      headers: await AuthService.instance.authHeaders(json: false),
    );
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load messages');
    }
    final rawMessages = (data['messages'] as List?) ?? [];
    if (afterId == 0) {
      await LocalApiCacheService.instance.putCached(
        'chat_thread_$chatId',
        jsonEncode(rawMessages),
      );
    }
    return rawMessages
        .map((e) => UsedChatMessage.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<UsedChatMessage> sendChatMessage(
    int chatId, {
    required String content,
    String messageType = 'text',
  }) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/messages'),
          headers: await AuthService.instance.authHeaders(),
          body: jsonEncode({
            'message_type': messageType,
            'content': content.trim(),
          }),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to send message');
    }
    return UsedChatMessage.fromJson(data['message'] as Map<String, dynamic>);
  }

  Future<UsedChatMessage> sharePhoneInChat(int chatId) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/share-phone'),
          headers: await AuthService.instance.authHeaders(),
        )
        .timeout(const Duration(seconds: 30));
    final data = _decodeMapResponse(res);
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to share phone');
    }
    return UsedChatMessage.fromJson(data['message'] as Map<String, dynamic>);
  }
}

class _CachedListings {
  final List<UsedVehicleListing> items;
  final DateTime fetchedAt;

  const _CachedListings({required this.items, required this.fetchedAt});
}
