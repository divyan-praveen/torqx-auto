import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'local_api_cache_service.dart';
import 'my_garage_service.dart';

class BillItem {
  final String name;
  final int quantity;
  final double price;

  const BillItem({
    required this.name,
    required this.quantity,
    required this.price,
  });

  factory BillItem.fromJson(Map<String, dynamic> json) {
    final qty = json['quantity'] is int
        ? json['quantity'] as int
        : int.tryParse('${json['quantity'] ?? json['qty'] ?? 1}') ?? 1;
    final rawPrice =
        json['price'] ?? json['unit_price'] ?? json['rate'] ?? json['amount'];
    final price = rawPrice is num
        ? rawPrice.toDouble()
        : double.tryParse('${rawPrice ?? 0}') ?? 0.0;
    return BillItem(
      name: (json['name'] ?? json['item_name'] ?? json['service_name'] ?? 'Service')
          .toString(),
      quantity: qty > 0 ? qty : 1,
      price: price,
    );
  }
}

class ActiveVisit {
  final String visitRef;
  final int garageId;
  final String garageName;
  final String vehicleNumber;
  final String? vehicleType;
  final String status;
  final double? billTotal;
  final List<BillItem> billItems;
  final bool isFreeTier;
  final DateTime? deliveredAt;
  final DateTime? expiresAt;

  const ActiveVisit({
    required this.visitRef,
    required this.garageId,
    required this.garageName,
    required this.vehicleNumber,
    this.vehicleType,
    required this.status,
    this.billTotal,
    this.billItems = const [],
    this.isFreeTier = true,
    this.deliveredAt,
    this.expiresAt,
  });

  String get visitKey => '${garageId}_$visitRef';

  ActiveVisit copyWith({String? vehicleType}) {
    return ActiveVisit(
      visitRef: visitRef,
      garageId: garageId,
      garageName: garageName,
      vehicleNumber: vehicleNumber,
      vehicleType: vehicleType ?? this.vehicleType,
      status: status,
      billTotal: billTotal,
      billItems: billItems,
      isFreeTier: isFreeTier,
      deliveredAt: deliveredAt,
      expiresAt: expiresAt,
    );
  }

  factory ActiveVisit.fromJson(Map<String, dynamic> json) {
    final rawBill = json['bill_total'];
    double? bill;
    if (rawBill is num) {
      bill = rawBill.toDouble();
    } else if (rawBill != null) {
      bill = double.tryParse(rawBill.toString());
    }

    final rawItems = json['bill_items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => BillItem.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <BillItem>[];

    return ActiveVisit(
      visitRef: (json['visit_ref'] ?? '').toString(),
      garageId: json['garage_id'] is int
          ? json['garage_id'] as int
          : int.tryParse('${json['garage_id'] ?? 0}') ?? 0,
      garageName: (json['garage_name'] ?? 'TorQx Garage').toString(),
      vehicleNumber: (json['vehicle_number'] ?? '').toString().trim().toUpperCase(),
      vehicleType: (() {
        final raw = json['vehicle_type']?.toString().trim();
        return (raw != null && raw.isNotEmpty) ? raw : null;
      })(),
      status: (json['status'] ?? 'Waiting for Garage').toString(),
      billTotal: bill,
      billItems: items,
      isFreeTier: json['is_free_tier'] == true || json['is_free_tier'] == 1,
      deliveredAt: json['delivered_at'] != null
          ? DateTime.tryParse(json['delivered_at'].toString())
          : null,
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'].toString())
          : null,
    );
  }
}

class ActiveVisitsService {
  ActiveVisitsService._();
  static final ActiveVisitsService instance = ActiveVisitsService._();

  static const String _seenDeliveredPrefsKey = 'torqx_seen_delivered_visits';
  static const String _pendingDeliveredPrefsKey = 'torqx_pending_delivered_visits';
  static const String _hiddenServicePrefsKey = 'torqx_hidden_service_visits';

  final ValueNotifier<int> visitsVersion = ValueNotifier<int>(0);
  final Set<String> _shownThisCycle = <String>{};
  bool _cycleInitialized = false;
  List<ActiveVisit>? _memoryVisits;
  int? _memoryUserId;

  void notifyChanged() {
    visitsVersion.value++;
  }

  List<ActiveVisit>? getMemoryVisitsForUser(int? userId) {
    if (userId == null || _memoryUserId != userId) return null;
    return _memoryVisits;
  }

  Future<List<ActiveVisit>?> getCachedVisits() async {
    try {
      final userId = AuthService.instance.currentUserNotifier.value?.id;
      if (userId == null) return null;
      final rawJson =
          await LocalApiCacheService.instance.getCached('active_visits_$userId');
      if (rawJson == null || rawJson.trim().isEmpty) return null;
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return null;
      final visits = await _parseAndFilterRawList(decoded);
      _memoryVisits = visits;
      _memoryUserId = userId;
      return visits;
    } catch (_) {
      return null;
    }
  }

  Future<List<ActiveVisit>> _parseAndFilterRawList(List rawList) async {
    final prefs = await SharedPreferences.getInstance();
    final hiddenKeys =
        (prefs.getStringList(_hiddenServicePrefsKey) ?? const <String>[])
            .toSet();
    final now = DateTime.now();
    final visits = rawList
        .whereType<Map>()
        .map((e) => ActiveVisit.fromJson(Map<String, dynamic>.from(e)))
        .where((v) =>
            (v.expiresAt == null || v.expiresAt!.isAfter(now)) &&
            !hiddenKeys.contains(v.visitKey))
        .toList();

    if (visits.any((v) => v.vehicleType == null)) {
      try {
        final saved = await MyGarageService.instance.getVehicles();
        if (saved.isNotEmpty) {
          String normPlate(String s) =>
              s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
          for (int i = 0; i < visits.length; i++) {
            if (visits[i].vehicleType != null) continue;
            final targetPlate = normPlate(visits[i].vehicleNumber);
            if (targetPlate.isEmpty) continue;
            for (final gv in saved) {
              final nickPlate = normPlate(gv.nickname ?? '');
              if (nickPlate.isNotEmpty && nickPlate == targetPlate) {
                visits[i] = visits[i].copyWith(
                  vehicleType: gv.vehicleCategory == 'bike'
                      ? '2-Wheeler'
                      : '4-Wheeler',
                );
                break;
              }
            }
          }
        }
      } catch (_) {}
    }

    return visits;
  }

  /// Filters visits for HomeScreen:
  /// - Excludes Cancelled/Dismissed visits.
  /// - Shows each Delivered visit only once on HomeScreen; on the next refresh
  ///   (or app relaunch), moves previously shown Delivered keys into
  ///   SharedPreferences (`torqx_seen_delivered_visits`) so they stay hidden.
  Future<List<ActiveVisit>> filterForHome(
    List<ActiveVisit> visits, {
    bool advanceCycle = true,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seenKeys =
          (prefs.getStringList(_seenDeliveredPrefsKey) ?? const <String>[]).toSet();

      if (advanceCycle) {
        if (!_cycleInitialized) {
          final prevPending =
              prefs.getStringList(_pendingDeliveredPrefsKey) ?? const <String>[];
          if (prevPending.isNotEmpty) {
            seenKeys.addAll(prevPending);
            await prefs.setStringList(_seenDeliveredPrefsKey, seenKeys.toList());
            await prefs.remove(_pendingDeliveredPrefsKey);
          }
          _cycleInitialized = true;
        } else if (_shownThisCycle.isNotEmpty) {
          seenKeys.addAll(_shownThisCycle);
          await prefs.setStringList(_seenDeliveredPrefsKey, seenKeys.toList());
          _shownThisCycle.clear();
          await prefs.remove(_pendingDeliveredPrefsKey);
        }
      }

      final result = <ActiveVisit>[];
      final newlyShown = <String>[];
      for (final v in visits) {
        final s = v.status.trim().toLowerCase();
        if (s.contains('cancel') || s.contains('dismiss')) {
          continue;
        }
        if (s.contains('deliver') || s.contains('complet')) {
          if (seenKeys.contains(v.visitKey)) {
            continue;
          }
          if (advanceCycle) {
            _shownThisCycle.add(v.visitKey);
            newlyShown.add(v.visitKey);
          }
        }
        result.add(v);
      }

      if (advanceCycle && newlyShown.isNotEmpty) {
        await prefs.setStringList(_pendingDeliveredPrefsKey, newlyShown);
      }
      return result;
    } catch (_) {
      return visits.where((v) {
        final s = v.status.trim().toLowerCase();
        return !s.contains('cancel') && !s.contains('dismiss');
      }).toList();
    }
  }

  Future<bool> deleteVisit(ActiveVisit visit) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hidden =
          (prefs.getStringList(_hiddenServicePrefsKey) ?? const <String>[]).toSet();
      hidden.add(visit.visitKey);
      await prefs.setStringList(_hiddenServicePrefsKey, hidden.toList());

      if (_memoryVisits != null) {
        _memoryVisits = _memoryVisits!
            .where((v) => v.visitKey != visit.visitKey)
            .toList();
      }
      final userId = AuthService.instance.currentUserNotifier.value?.id;
      if (userId != null) {
        final cacheKey = 'active_visits_$userId';
        final rawJson = await LocalApiCacheService.instance.getCached(cacheKey);
        if (rawJson != null && rawJson.trim().isNotEmpty) {
          final decoded = jsonDecode(rawJson);
          if (decoded is List) {
            final updated = decoded.where((item) {
              if (item is! Map) return true;
              final gId = item['garage_id'] is int
                  ? item['garage_id'] as int
                  : int.tryParse('${item['garage_id'] ?? 0}') ?? 0;
              final ref = (item['visit_ref'] ?? '').toString();
              return '${gId}_$ref' != visit.visitKey;
            }).toList();
            await LocalApiCacheService.instance
                .putCached(cacheKey, jsonEncode(updated));
          }
        }
      }

      final token = await AuthService.instance.getToken();
      if (token != null && token.isNotEmpty) {
        final uri = Uri.parse(
          '${ApiConfig.baseUrl}/customer/active-visits/${Uri.encodeComponent(visit.visitRef)}'
          '?garage_id=${visit.garageId}&is_free_tier=${visit.isFreeTier}',
        );
        await http
            .delete(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));
      }
      notifyChanged();
      return true;
    } catch (e) {
      debugPrint('[ActiveVisitsService] Silent delete error: $e');
      return false;
    }
  }

  /// Fetches private per-visit active visits for the logged-in customer.
  /// Silently returns [] if logged out or offline.
  Future<List<ActiveVisit>> fetchActiveVisits() async {
    try {
      final token = await AuthService.instance.getToken();
      if (token == null || token.isEmpty) {
        _memoryVisits = null;
        _memoryUserId = null;
        return const [];
      }
      final userId = AuthService.instance.currentUserNotifier.value?.id;

      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/customer/active-visits'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) {
        return getMemoryVisitsForUser(userId) ?? const [];
      }

      final decoded = jsonDecode(res.body);
      if (decoded is Map &&
          decoded['success'] == true &&
          decoded['visits'] is List) {
        final rawList = decoded['visits'] as List;
        if (userId != null) {
          await LocalApiCacheService.instance
              .putCached('active_visits_$userId', jsonEncode(rawList));
        }
        final visits = await _parseAndFilterRawList(rawList);
        _memoryVisits = visits;
        _memoryUserId = userId;
        return visits;
      }
      return getMemoryVisitsForUser(userId) ?? const [];
    } catch (e) {
      debugPrint('[ActiveVisitsService] Silent fetch error: $e');
      final userId = AuthService.instance.currentUserNotifier.value?.id;
      return getMemoryVisitsForUser(userId) ?? const [];
    }
  }
}
