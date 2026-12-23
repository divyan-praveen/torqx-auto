import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class StateFuelPrice {
  final String stateCode;
  final String stateName;
  final double petrolPrice;
  final double dieselPrice;
  final double cngPrice;
  final double evHomeKwh;
  final double evPublicAcKwh;
  final double evPublicDcKwh;

  const StateFuelPrice({
    required this.stateCode,
    required this.stateName,
    required this.petrolPrice,
    required this.dieselPrice,
    required this.cngPrice,
    required this.evHomeKwh,
    required this.evPublicAcKwh,
    required this.evPublicDcKwh,
  });

  factory StateFuelPrice.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v, double fallback) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? fallback;
    }

    return StateFuelPrice(
      stateCode: (json['state_code'] ?? 'KA').toString().toUpperCase(),
      stateName: (json['state_name'] ?? 'Karnataka').toString(),
      petrolPrice: toDouble(json['petrol_price'], 111.77),
      dieselPrice: toDouble(json['diesel_price'], 99.36),
      cngPrice: toDouble(json['cng_price'], 87.50),
      evHomeKwh: toDouble(json['ev_home_kwh'], 7.00),
      evPublicAcKwh: toDouble(json['ev_public_ac_kwh'], 12.00),
      evPublicDcKwh: toDouble(json['ev_public_dc_kwh'], 20.00),
    );
  }

  Map<String, dynamic> toJson() => {
        'state_code': stateCode,
        'state_name': stateName,
        'petrol_price': petrolPrice,
        'diesel_price': dieselPrice,
        'cng_price': cngPrice,
        'ev_home_kwh': evHomeKwh,
        'ev_public_ac_kwh': evPublicAcKwh,
        'ev_public_dc_kwh': evPublicDcKwh,
      };
}

class FuelPriceService {
  FuelPriceService._();
  static final FuelPriceService instance = FuelPriceService._();

  static const _cacheKey = 'torqx_state_fuel_prices_v1';
  static const _cacheTsKey = 'torqx_state_fuel_prices_ts_v1';
  static const _cacheTtlMs = 60 * 60 * 1000; // 1 hour

  List<StateFuelPrice>? _memoryCache;

  /// Built-in baseline late-2026 rates for all 28 Indian States & 8 UTs.
  static const List<StateFuelPrice> fallbackStates = [
    StateFuelPrice(stateCode: 'AN', stateName: 'Andaman and Nicobar Islands', petrolPrice: 90.40, dieselPrice: 85.60, cngPrice: 80.00, evHomeKwh: 6.50, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'AP', stateName: 'Andhra Pradesh', petrolPrice: 117.38, dieselPrice: 105.07, cngPrice: 92.00, evHomeKwh: 7.10, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'AR', stateName: 'Arunachal Pradesh', petrolPrice: 99.10, dieselPrice: 88.45, cngPrice: 85.00, evHomeKwh: 6.00, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'AS', stateName: 'Assam', petrolPrice: 104.25, dieselPrice: 95.80, cngPrice: 86.00, evHomeKwh: 6.80, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'BR', stateName: 'Bihar', petrolPrice: 113.45, dieselPrice: 100.12, cngPrice: 89.50, evHomeKwh: 7.40, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'CH', stateName: 'Chandigarh', petrolPrice: 102.25, dieselPrice: 90.40, cngPrice: 82.00, evHomeKwh: 5.60, evPublicAcKwh: 10.50, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'CG', stateName: 'Chhattisgarh', petrolPrice: 108.90, dieselPrice: 100.35, cngPrice: 88.00, evHomeKwh: 6.50, evPublicAcKwh: 11.50, evPublicDcKwh: 19.50),
    StateFuelPrice(stateCode: 'DN', stateName: 'Dadra and Nagar Haveli and Daman and Diu', petrolPrice: 101.80, dieselPrice: 95.10, cngPrice: 79.00, evHomeKwh: 5.50, evPublicAcKwh: 10.50, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'DL', stateName: 'Delhi', petrolPrice: 102.12, dieselPrice: 95.20, cngPrice: 76.00, evHomeKwh: 5.50, evPublicAcKwh: 10.00, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'GA', stateName: 'Goa', petrolPrice: 103.65, dieselPrice: 94.80, cngPrice: 84.00, evHomeKwh: 5.90, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'GJ', stateName: 'Gujarat', petrolPrice: 102.74, dieselPrice: 98.37, cngPrice: 79.00, evHomeKwh: 6.40, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'HR', stateName: 'Haryana', petrolPrice: 103.20, dieselPrice: 95.95, cngPrice: 81.50, evHomeKwh: 6.75, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'HP', stateName: 'Himachal Pradesh', petrolPrice: 103.40, dieselPrice: 94.50, cngPrice: 84.00, evHomeKwh: 5.60, evPublicAcKwh: 10.50, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'JK', stateName: 'Jammu and Kashmir', petrolPrice: 106.40, dieselPrice: 91.80, cngPrice: 84.00, evHomeKwh: 5.40, evPublicAcKwh: 10.50, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'JH', stateName: 'Jharkhand', petrolPrice: 106.50, dieselPrice: 99.40, cngPrice: 88.00, evHomeKwh: 6.80, evPublicAcKwh: 11.50, evPublicDcKwh: 19.50),
    StateFuelPrice(stateCode: 'KA', stateName: 'Karnataka', petrolPrice: 111.77, dieselPrice: 99.36, cngPrice: 87.50, evHomeKwh: 7.20, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'KL', stateName: 'Kerala', petrolPrice: 114.65, dieselPrice: 104.20, cngPrice: 90.00, evHomeKwh: 7.00, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'LA', stateName: 'Ladakh', petrolPrice: 109.20, dieselPrice: 94.50, cngPrice: 86.00, evHomeKwh: 5.50, evPublicAcKwh: 10.50, evPublicDcKwh: 18.00),
    StateFuelPrice(stateCode: 'LD', stateName: 'Lakshadweep', petrolPrice: 108.50, dieselPrice: 101.20, cngPrice: 85.00, evHomeKwh: 6.80, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'MP', stateName: 'Madhya Pradesh', petrolPrice: 114.80, dieselPrice: 100.90, cngPrice: 89.00, evHomeKwh: 7.10, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'MH', stateName: 'Maharashtra', petrolPrice: 112.40, dieselPrice: 99.05, cngPrice: 79.00, evHomeKwh: 8.50, evPublicAcKwh: 12.50, evPublicDcKwh: 20.50),
    StateFuelPrice(stateCode: 'MN', stateName: 'Manipur', petrolPrice: 106.80, dieselPrice: 93.40, cngPrice: 86.00, evHomeKwh: 6.50, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'ML', stateName: 'Meghalaya', petrolPrice: 104.10, dieselPrice: 94.60, cngPrice: 85.00, evHomeKwh: 6.40, evPublicAcKwh: 11.00, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'MZ', stateName: 'Mizoram', petrolPrice: 105.30, dieselPrice: 94.10, cngPrice: 85.00, evHomeKwh: 6.30, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'NL', stateName: 'Nagaland', petrolPrice: 105.90, dieselPrice: 94.75, cngPrice: 85.50, evHomeKwh: 6.40, evPublicAcKwh: 11.00, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'OD', stateName: 'Odisha', petrolPrice: 109.60, dieselPrice: 100.40, cngPrice: 88.50, evHomeKwh: 6.40, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'PY', stateName: 'Puducherry', petrolPrice: 103.85, dieselPrice: 96.40, cngPrice: 83.00, evHomeKwh: 5.60, evPublicAcKwh: 10.50, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'PB', stateName: 'Punjab', petrolPrice: 104.95, dieselPrice: 95.30, cngPrice: 84.50, evHomeKwh: 6.70, evPublicAcKwh: 11.50, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'RJ', stateName: 'Rajasthan', petrolPrice: 112.30, dieselPrice: 100.15, cngPrice: 86.50, evHomeKwh: 7.30, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'SK', stateName: 'Sikkim', petrolPrice: 108.40, dieselPrice: 97.60, cngPrice: 86.00, evHomeKwh: 5.80, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'TN', stateName: 'Tamil Nadu', petrolPrice: 108.92, dieselPrice: 100.52, cngPrice: 85.00, evHomeKwh: 5.80, evPublicAcKwh: 11.50, evPublicDcKwh: 19.50),
    StateFuelPrice(stateCode: 'TS', stateName: 'Telangana', petrolPrice: 115.60, dieselPrice: 103.85, cngPrice: 91.00, evHomeKwh: 7.20, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
    StateFuelPrice(stateCode: 'TR', stateName: 'Tripura', petrolPrice: 105.10, dieselPrice: 94.20, cngPrice: 82.00, evHomeKwh: 6.50, evPublicAcKwh: 11.00, evPublicDcKwh: 19.00),
    StateFuelPrice(stateCode: 'UP', stateName: 'Uttar Pradesh', petrolPrice: 102.65, dieselPrice: 95.60, cngPrice: 83.50, evHomeKwh: 6.90, evPublicAcKwh: 11.50, evPublicDcKwh: 19.50),
    StateFuelPrice(stateCode: 'UK', stateName: 'Uttarakhand', petrolPrice: 102.90, dieselPrice: 95.40, cngPrice: 84.00, evHomeKwh: 6.10, evPublicAcKwh: 11.00, evPublicDcKwh: 18.50),
    StateFuelPrice(stateCode: 'WB', stateName: 'West Bengal', petrolPrice: 112.80, dieselPrice: 99.65, cngPrice: 88.00, evHomeKwh: 7.60, evPublicAcKwh: 12.00, evPublicDcKwh: 20.00),
  ];

  static const Map<String, List<double>> _stateCentroids = {
    'AP': [15.9129, 79.7400],
    'AR': [28.2180, 94.7278],
    'AS': [26.2006, 92.9376],
    'BR': [25.0961, 85.3131],
    'CG': [21.2787, 81.8661],
    'GA': [15.2993, 74.1240],
    'GJ': [22.2587, 71.1924],
    'HR': [29.0588, 76.0856],
    'HP': [31.1048, 77.1734],
    'JH': [23.6102, 85.2799],
    'KA': [15.3173, 75.7139],
    'KL': [10.8505, 76.2711],
    'MP': [22.9734, 78.6569],
    'MH': [19.7515, 75.7139],
    'MN': [24.6637, 93.9063],
    'ML': [25.4670, 91.3662],
    'MZ': [23.1645, 92.9376],
    'NL': [26.1584, 94.5624],
    'OD': [20.9517, 85.0985],
    'PB': [31.1471, 75.3412],
    'RJ': [27.0238, 74.2179],
    'SK': [27.5330, 88.5122],
    'TN': [11.1271, 78.6569],
    'TS': [18.1124, 79.0193],
    'TR': [23.9408, 91.9882],
    'UP': [26.8467, 80.9462],
    'UK': [30.0668, 79.0193],
    'WB': [22.9868, 87.8550],
    'AN': [11.7401, 92.6586],
    'CH': [30.7333, 76.7794],
    'DN': [20.3974, 72.8328],
    'DL': [28.7041, 77.1025],
    'JK': [33.7782, 76.5762],
    'LA': [34.1526, 77.5771],
    'LD': [10.5667, 72.6417],
    'PY': [11.9416, 79.8083],
  };

  Future<List<StateFuelPrice>> getFuelPrices({bool forceRefresh = false}) async {
    if (!forceRefresh && _memoryCache != null && _memoryCache!.isNotEmpty) {
      return _memoryCache!;
    }

    final prefs = await SharedPreferences.getInstance();
    if (!forceRefresh) {
      final cachedRaw = prefs.getString(_cacheKey);
      final cachedTs = prefs.getInt(_cacheTsKey) ?? 0;
      if (cachedRaw != null &&
          cachedRaw.isNotEmpty &&
          DateTime.now().millisecondsSinceEpoch - cachedTs < _cacheTtlMs) {
        try {
          final decoded = (jsonDecode(cachedRaw) as List)
              .whereType<Map>()
              .map((e) => StateFuelPrice.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (decoded.isNotEmpty) {
            _memoryCache = decoded;
            return decoded;
          }
        } catch (_) {}
      }
    }

    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/fuel-prices'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (json['states'] as List?)
                ?.whereType<Map>()
                .map((e) => StateFuelPrice.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const <StateFuelPrice>[];
        if (list.isNotEmpty) {
          _memoryCache = list;
          await prefs.setString(
            _cacheKey,
            jsonEncode(list.map((e) => e.toJson()).toList()),
          );
          await prefs.setInt(_cacheTsKey, DateTime.now().millisecondsSinceEpoch);
          return list;
        }
      }
    } catch (_) {}

    // Offline fallback: stale cache if present, else built-in 36 states/UTs
    final staleRaw = prefs.getString(_cacheKey);
    if (staleRaw != null && staleRaw.isNotEmpty) {
      try {
        final decoded = (jsonDecode(staleRaw) as List)
            .whereType<Map>()
            .map((e) => StateFuelPrice.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (decoded.isNotEmpty) {
          _memoryCache = decoded;
          return decoded;
        }
      } catch (_) {}
    }

    _memoryCache = fallbackStates;
    return fallbackStates;
  }

  Future<StateFuelPrice> resolveStateFromCoordinates(
    double lat,
    double lng,
  ) async {
    final states = await getFuelPrices();
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=5&addressdetails=1',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final addr = json['address'];
        if (addr is Map) {
          final rawState =
              (addr['state'] ?? addr['state_district'] ?? addr['city'] ?? '')
                  .toString();
          final matched = _matchStateByName(rawState, states);
          if (matched != null) return matched;
        }
      }
    } catch (_) {}

    // Nearest centroid fallback
    String bestCode = 'KA';
    double bestDist = double.infinity;
    for (final entry in _stateCentroids.entries) {
      final dLat = lat - entry.value[0];
      final dLng = lng - entry.value[1];
      final dist = math.sqrt(dLat * dLat + dLng * dLng);
      if (dist < bestDist) {
        bestDist = dist;
        bestCode = entry.key;
      }
    }
    return states.firstWhere(
      (s) => s.stateCode == bestCode,
      orElse: () => states.first,
    );
  }

  StateFuelPrice? _matchStateByName(
    String rawName,
    List<StateFuelPrice> states,
  ) {
    final norm = rawName.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (norm.isEmpty) return null;

    if (norm.contains('delhi') || norm.contains('newdelhi')) {
      return states.firstWhere(
        (s) => s.stateCode == 'DL',
        orElse: () => states.first,
      );
    }
    if (norm.contains('orissa')) {
      return states.firstWhere(
        (s) => s.stateCode == 'OD',
        orElse: () => states.first,
      );
    }
    if (norm.contains('pondicherry')) {
      return states.firstWhere(
        (s) => s.stateCode == 'PY',
        orElse: () => states.first,
      );
    }
    for (final s in states) {
      final sNorm = s.stateName.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      if (sNorm == norm || sNorm.contains(norm) || norm.contains(sNorm)) {
        return s;
      }
    }
    return null;
  }
}
