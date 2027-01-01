import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

class ActiveVisit {
  final String visitRef;
  final int garageId;
  final String garageName;
  final String vehicleNumber;
  final String status;
  final double? billTotal;
  final bool isFreeTier;
  final DateTime? deliveredAt;
  final DateTime? expiresAt;

  const ActiveVisit({
    required this.visitRef,
    required this.garageId,
    required this.garageName,
    required this.vehicleNumber,
    required this.status,
    this.billTotal,
    this.isFreeTier = true,
    this.deliveredAt,
    this.expiresAt,
  });

  factory ActiveVisit.fromJson(Map<String, dynamic> json) {
    final rawBill = json['bill_total'];
    double? bill;
    if (rawBill is num) {
      bill = rawBill.toDouble();
    } else if (rawBill != null) {
      bill = double.tryParse(rawBill.toString());
    }

    return ActiveVisit(
      visitRef: (json['visit_ref'] ?? '').toString(),
      garageId: json['garage_id'] is int
          ? json['garage_id'] as int
          : int.tryParse('${json['garage_id'] ?? 0}') ?? 0,
      garageName: (json['garage_name'] ?? 'TorQx Garage').toString(),
      vehicleNumber: (json['vehicle_number'] ?? '').toString().toUpperCase(),
      status: (json['status'] ?? 'Waiting for Garage').toString(),
      billTotal: bill,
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

  final ValueNotifier<int> visitsVersion = ValueNotifier<int>(0);

  void notifyChanged() {
    visitsVersion.value++;
  }

  /// Fetches private per-visit active visits for the logged-in customer.
  /// Silently returns [] if logged out or offline.
  Future<List<ActiveVisit>> fetchActiveVisits() async {
    try {
      final token = await AuthService.instance.getToken();
      if (token == null || token.isEmpty) {
        return const [];
      }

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
        return const [];
      }

      final decoded = jsonDecode(res.body);
      if (decoded is Map &&
          decoded['success'] == true &&
          decoded['visits'] is List) {
        final now = DateTime.now();
        return (decoded['visits'] as List)
            .whereType<Map>()
            .map((e) => ActiveVisit.fromJson(Map<String, dynamic>.from(e)))
            .where((v) => v.expiresAt == null || v.expiresAt!.isAfter(now))
            .toList();
      }
      return const [];
    } catch (e) {
      debugPrint('[ActiveVisitsService] Silent fetch error: $e');
      return const [];
    }
  }
}
