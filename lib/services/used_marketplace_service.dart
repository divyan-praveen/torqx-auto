import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/used_marketplace_models.dart';
import 'auth_service.dart';

class UsedMarketplaceService {
  UsedMarketplaceService._();
  static final UsedMarketplaceService instance = UsedMarketplaceService._();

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
    String sort = 'newest',
    int page = 1,
  }) async {
    final params = <String, String>{
      'sort': sort,
      'page': '$page',
      'limit': '24',
    };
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
    final res = await http.get(uri, headers: await AuthService.instance.authHeaders());
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load listings');
    }
    final list = (data['listings'] as List?) ?? [];
    return list.map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<UsedVehicleListing> fetchListingDetail(int id) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id'),
      headers: await AuthService.instance.authHeaders(),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load listing details');
    }
    return UsedVehicleListing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<List<UsedVehicleListing>> fetchMyListings() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/mine'),
      headers: await AuthService.instance.authHeaders(),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load your listings');
    }
    final list = (data['listings'] as List?) ?? [];
    return list.map((e) => UsedVehicleListing.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Map<String, dynamic>?> lookupVehiclePlate(String plate) async {
    final clean = plate.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length < 6) return null;
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/vehicle/$clean'));
    if (res.statusCode != 200) return null;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data['success'] == true && data['vehicle'] is Map<String, dynamic>) {
      return data['vehicle'] as Map<String, dynamic>;
    }
    return null;
  }

  Future<List<String>> uploadPhotos(List<File> files) async {
    final token = await AuthService.instance.getToken();
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/upload-photos'),
    );
    if (token != null && token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    for (final f in files.take(8)) {
      req.files.add(await http.MultipartFile.fromPath('photos', f.path));
    }
    final streamed = await req.send();
    final body = await streamed.stream.bytesToString();
    final data = jsonDecode(body) as Map<String, dynamic>;
    if (streamed.statusCode < 200 || streamed.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Photo upload failed');
    }
    return ((data['urls'] as List?) ?? []).map((e) => e.toString()).toList();
  }

  Future<UsedVehicleListing> createListing(Map<String, dynamic> payload) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode(payload),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to publish listing');
    }
    return UsedVehicleListing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<UsedVehicleListing> updateListing(int id, Map<String, dynamic> payload) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode(payload),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update listing');
    }
    return UsedVehicleListing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<void> renewListing(int id) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id/renew'),
      headers: await AuthService.instance.authHeaders(),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to renew listing');
    }
  }

  Future<void> updateListingStatus(int id, String status) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/used-vehicles/$id/status'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode({'status': status}),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update status');
    }
  }

  // ── Dealerships & Multi-Branch ──

  Future<({DealerProfile? dealer, List<DealerBranch> branches, List<DealerBranch> managedBranches})>
      fetchMyDealership() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/dealers/mine'),
      headers: await AuthService.instance.authHeaders(),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load dealership');
    }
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

  Future<void> registerDealership(Map<String, dynamic> payload) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/dealers/register'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode(payload),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to register dealership');
    }
  }

  Future<void> saveBranch({int? branchId, required Map<String, dynamic> payload}) async {
    final uri = branchId != null
        ? Uri.parse('${ApiConfig.baseUrl}/dealers/branches/$branchId')
        : Uri.parse('${ApiConfig.baseUrl}/dealers/branches');
    final headers = await AuthService.instance.authHeaders();
    final res = branchId != null
        ? await http.put(uri, headers: headers, body: jsonEncode(payload))
        : await http.post(uri, headers: headers, body: jsonEncode(payload));
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to save branch');
    }
  }

  Future<({DealerProfile dealer, List<DealerBranch> branches, List<UsedVehicleListing> listings})>
      fetchDealerStorefront(int dealerId, {int? branchId}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/dealers/$dealerId/storefront').replace(
      queryParameters: branchId != null ? {'branch_id': '$branchId'} : null,
    );
    final res = await http.get(uri);
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load storefront');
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
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/used-chats/start'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode({
        'listing_id': listingId,
        if (initialMessage != null && initialMessage.trim().isNotEmpty)
          'initial_message': initialMessage.trim(),
      }),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to start chat');
    }
    return int.parse('${data['chat']['id']}');
  }

  Future<({List<UsedChatThread> buying, List<UsedChatThread> selling})> fetchChats({
    int? branchId,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-chats').replace(
      queryParameters: branchId != null ? {'branch_id': '$branchId'} : null,
    );
    final res = await http.get(uri, headers: await AuthService.instance.authHeaders());
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load chats');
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

  Future<List<UsedChatMessage>> fetchChatMessages(int chatId, {int afterId = 0}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/messages')
        .replace(queryParameters: {'after_id': '$afterId'});
    final res = await http.get(uri, headers: await AuthService.instance.authHeaders());
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to load messages');
    }
    return ((data['messages'] as List?) ?? [])
        .map((e) => UsedChatMessage.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<UsedChatMessage> sendChatMessage(
    int chatId, {
    required String content,
    String messageType = 'text',
  }) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/messages'),
      headers: await AuthService.instance.authHeaders(),
      body: jsonEncode({
        'message_type': messageType,
        'content': content.trim(),
      }),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to send message');
    }
    return UsedChatMessage.fromJson(data['message'] as Map<String, dynamic>);
  }

  Future<UsedChatMessage> sharePhoneInChat(int chatId) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/used-chats/$chatId/share-phone'),
      headers: await AuthService.instance.authHeaders(),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to share phone');
    }
    return UsedChatMessage.fromJson(data['message'] as Map<String, dynamic>);
  }
}
