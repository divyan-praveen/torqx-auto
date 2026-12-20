import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class TaxSlab {
  final double maxLakh;
  final double ratePct;

  const TaxSlab({required this.maxLakh, required this.ratePct});

  factory TaxSlab.fromJson(Map<String, dynamic> json) {
    return TaxSlab(
      maxLakh: (json['max_lakh'] as num?)?.toDouble() ?? 9999.0,
      ratePct: (json['rate_pct'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'max_lakh': maxLakh,
        'rate_pct': ratePct,
      };
}

class StateRtoRule {
  final String stateCode;
  final String stateName;
  final bool isUt;
  final List<TaxSlab> carPetrolSlabs;
  final double carDieselSurchargePct;
  final List<TaxSlab> carEvSlabs;
  final List<TaxSlab> bikeIceSlabs;
  final double bikeEvRatePct;
  final double cessOnTaxPct;
  final int fixedRegHsrp4w;
  final int fixedRegHsrp2w;
  final String effectiveFrom;

  const StateRtoRule({
    required this.stateCode,
    required this.stateName,
    required this.isUt,
    required this.carPetrolSlabs,
    required this.carDieselSurchargePct,
    required this.carEvSlabs,
    required this.bikeIceSlabs,
    required this.bikeEvRatePct,
    required this.cessOnTaxPct,
    this.fixedRegHsrp4w = 2500,
    this.fixedRegHsrp2w = 1200,
    this.effectiveFrom = '2026-04-01',
  });

  factory StateRtoRule.fromJson(Map<String, dynamic> json) {
    List<TaxSlab> parseSlabs(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => TaxSlab.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return StateRtoRule(
      stateCode: (json['state_code'] ?? 'KA').toString(),
      stateName: (json['state_name'] ?? 'Karnataka').toString(),
      isUt: json['is_ut'] == true || json['is_ut'] == 1,
      carPetrolSlabs: parseSlabs(json['car_petrol_slabs']),
      carDieselSurchargePct:
          (json['car_diesel_surcharge_pct'] as num?)?.toDouble() ?? 0.0,
      carEvSlabs: parseSlabs(json['car_ev_slabs']),
      bikeIceSlabs: parseSlabs(json['bike_ice_slabs']),
      bikeEvRatePct: (json['bike_ev_rate_pct'] as num?)?.toDouble() ?? 0.0,
      cessOnTaxPct: (json['cess_on_tax_pct'] as num?)?.toDouble() ?? 0.0,
      fixedRegHsrp4w: (json['fixed_reg_hsrp_4w'] as num?)?.toInt() ?? 2500,
      fixedRegHsrp2w: (json['fixed_reg_hsrp_2w'] as num?)?.toInt() ?? 1200,
      effectiveFrom: (json['effective_from'] ?? '2026-04-01').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'state_code': stateCode,
        'state_name': stateName,
        'is_ut': isUt,
        'car_petrol_slabs': carPetrolSlabs.map((s) => s.toJson()).toList(),
        'car_diesel_surcharge_pct': carDieselSurchargePct,
        'car_ev_slabs': carEvSlabs.map((s) => s.toJson()).toList(),
        'bike_ice_slabs': bikeIceSlabs.map((s) => s.toJson()).toList(),
        'bike_ev_rate_pct': bikeEvRatePct,
        'cess_on_tax_pct': cessOnTaxPct,
        'fixed_reg_hsrp_4w': fixedRegHsrp4w,
        'fixed_reg_hsrp_2w': fixedRegHsrp2w,
        'effective_from': effectiveFrom,
      };
}

class OnRoadPriceBreakdown {
  final String stateCode;
  final String stateName;
  final double exShowroomLakh;
  final int exShowroomRupees;
  final int rtoRoadTaxRupees;
  final double effectiveRtoPct;
  final int insuranceRupees;
  final int tcsRupees;
  final int regFastagRupees;
  final int totalOnRoadRupees;
  final double totalOnRoadLakh;

  const OnRoadPriceBreakdown({
    required this.stateCode,
    required this.stateName,
    required this.exShowroomLakh,
    required this.exShowroomRupees,
    required this.rtoRoadTaxRupees,
    required this.effectiveRtoPct,
    required this.insuranceRupees,
    required this.tcsRupees,
    required this.regFastagRupees,
    required this.totalOnRoadRupees,
    required this.totalOnRoadLakh,
  });
}

class OnRoadPriceService {
  OnRoadPriceService._();
  static final OnRoadPriceService instance = OnRoadPriceService._();

  static const String _prefRulesKey = 'cached_state_rto_rules_v1';
  static const String _prefSelectedStateKey = 'selected_rto_state_code';
  static const String _prefAutoDetectedKey = 'state_auto_detected';

  List<StateRtoRule> _rules = List<StateRtoRule>.from(_defaultRules);
  bool _initialized = false;
  bool _syncInFlight = false;
  String _cachedStateCode = 'KA';
  bool _userManuallySelectedState = false;
  final ValueNotifier<String> stateCodeNotifier = ValueNotifier<String>('KA');

  String get cachedStateCode => _cachedStateCode;
  bool get userManuallySelectedState => _userManuallySelectedState;

  void markManualStateSelection() {
    _userManuallySelectedState = true;
  }

  static String formatRupees(int rupees) {
    final s = rupees.abs().toString();
    if (s.length <= 3) {
      return rupees < 0 ? '-Rs. $s' : 'Rs. $s';
    }
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    final formatted = '${groups.join(',')},$last3';
    return rupees < 0 ? '-Rs. $formatted' : 'Rs. $formatted';
  }

  List<StateRtoRule> get allRules => List<StateRtoRule>.unmodifiable(_rules);

  StateRtoRule ruleForCode(String code) {
    final upper = code.toUpperCase().trim();
    return _rules.firstWhere(
      (r) => r.stateCode == upper,
      orElse: () => _rules.firstWhere(
        (r) => r.stateCode == 'KA',
        orElse: () => _defaultRules.first,
      ),
    );
  }

  Future<void> initAndSync() async {
    if (!_initialized) {
      _initialized = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString(_prefRulesKey);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is List && decoded.isNotEmpty) {
            _rules = decoded
                .whereType<Map>()
                .map((e) => StateRtoRule.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
        }
      } catch (_) {}
    }
    // Silent background sync from server
    syncRulesFromServer();
  }

  Future<bool> syncRulesFromServer() async {
    if (_syncInFlight) return false;
    _syncInFlight = true;
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/catalog/tax-rules');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        if (body is Map && body['rules'] is List) {
          final list = (body['rules'] as List)
              .whereType<Map>()
              .map((e) => StateRtoRule.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (list.isNotEmpty) {
            _rules = list;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              _prefRulesKey,
              jsonEncode(list.map((r) => r.toJson()).toList()),
            );
            return true;
          }
        }
      }
    } catch (_) {
      // Offline fallback remains active
    } finally {
      _syncInFlight = false;
    }
    return false;
  }

  Future<String> getSavedStateCode() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_prefSelectedStateKey) ?? 'KA';
    _cachedStateCode = code;
    stateCodeNotifier.value = code;
    return code;
  }

  Future<void> saveSelectedStateCode(
    String stateCode, {
    bool autoDetected = false,
  }) async {
    final normalized = stateCode.toUpperCase().trim();
    _cachedStateCode = normalized;
    stateCodeNotifier.value = normalized;
    _userManuallySelectedState = !autoDetected;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSelectedStateKey, normalized);
    await prefs.setBool(_prefAutoDetectedKey, autoDetected);
  }

  String? _matchStateNameToCode(String rawState) {
    final clean = rawState
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return null;

    const aliases = <String, String>{
      'delhi': 'DL',
      'nct of delhi': 'DL',
      'new delhi': 'DL',
      'jammu and kashmir': 'JK',
      'andaman and nicobar islands': 'AN',
      'andaman and nicobar': 'AN',
      'dadra and nagar haveli and daman and diu': 'DN',
      'dadra and nagar haveli': 'DN',
      'daman and diu': 'DD',
      'puducherry': 'PY',
      'pondicherry': 'PY',
      'odisha': 'OR',
      'orissa': 'OR',
      'uttaranchal': 'UK',
      'uttarakhand': 'UK',
      'chhattisgarh': 'CG',
      'telangana': 'TS',
    };
    final aliasCode = aliases[clean];
    if (aliasCode != null) return aliasCode;

    for (final r in _rules) {
      final normRule = r.stateName
          .toLowerCase()
          .replaceAll('&', 'and')
          .replaceAll(RegExp(r'[^a-z\s]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (normRule == clean || clean.contains(normRule) || normRule.contains(clean)) {
        return r.stateCode;
      }
    }
    return null;
  }

  Future<String> _resolveStateFromCoords(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&addressdetails=1',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'TorqXAuto/1.0 (https://torqxauto.in)'})
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final addr = decoded['address'];
          if (addr is Map) {
            final stateRaw = (addr['state'] ?? addr['state_district'] ?? '').toString();
            final matched = _matchStateNameToCode(stateRaw);
            if (matched != null) return matched;
          }
        }
      }
    } catch (_) {}
    return _resolveStateFromLatLng(lat, lng);
  }

  /// Auto-detects user's Indian State/UT via GPS on app launch or login.
  /// Shows last saved state immediately, then refreshes via lastKnown + fresh GPS
  /// unless the user has manually overridden the state in this session.
  Future<String> autoDetectStateOnLaunchOrLogin({
    bool resetManualOverride = false,
  }) async {
    await initAndSync();
    if (resetManualOverride) {
      _userManuallySelectedState = false;
    }
    final saved = await getSavedStateCode();
    if (_userManuallySelectedState) {
      return saved;
    }

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 3));
      if (!serviceEnabled) return saved;

      var permission = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 3));
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission()
            .timeout(const Duration(seconds: 10));
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return saved;
      }

      Position? lastKnown;
      try {
        lastKnown = await Geolocator.getLastKnownPosition()
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
      if (lastKnown != null && !_userManuallySelectedState) {
        final quickCode =
            await _resolveStateFromCoords(lastKnown.latitude, lastKnown.longitude);
        if (!_userManuallySelectedState) {
          await saveSelectedStateCode(quickCode, autoDetected: true);
        }
      }

      try {
        final fresh = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 8),
          ),
        ).timeout(const Duration(seconds: 8));
        if (!_userManuallySelectedState) {
          final freshCode =
              await _resolveStateFromCoords(fresh.latitude, fresh.longitude);
          if (!_userManuallySelectedState) {
            await saveSelectedStateCode(freshCode, autoDetected: true);
            return freshCode;
          }
        }
      } catch (_) {}
    } catch (_) {}

    return _cachedStateCode;
  }

  /// Auto-detects user's Indian State/UT via GPS once and caches it.
  /// If user already has a saved state, returns it without prompting GPS again.
  Future<String> detectUserStateOnce() async {
    await initAndSync();
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_prefSelectedStateKey);
    if (existing != null && existing.isNotEmpty) {
      _cachedStateCode = existing;
      stateCodeNotifier.value = existing;
      return existing;
    }
    return detectStateWithGps(saveResult: true);
  }

  /// Explicitly queries GPS (8s timeout) and resolves the Indian State/UT.
  Future<String> detectStateWithGps({bool saveResult = true}) async {
    _userManuallySelectedState = false;
    String resolved = _cachedStateCode;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 3));
      if (serviceEnabled) {
        var permission = await Geolocator.checkPermission()
            .timeout(const Duration(seconds: 3));
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission()
              .timeout(const Duration(seconds: 10));
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          Position? pos;
          try {
            pos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.low,
                timeLimit: Duration(seconds: 8),
              ),
            ).timeout(const Duration(seconds: 8));
          } catch (_) {
            try {
              pos = await Geolocator.getLastKnownPosition()
                  .timeout(const Duration(seconds: 2));
            } catch (_) {}
          }
          if (pos != null) {
            resolved = await _resolveStateFromCoords(pos.latitude, pos.longitude);
          }
        }
      }
    } catch (_) {}
    if (saveResult) {
      await saveSelectedStateCode(resolved, autoDetected: true);
    }
    return resolved;
  }

  OnRoadPriceBreakdown calculateBreakdown({
    required double exShowroomLakh,
    required String stateCode,
    required String vehicleCategory,
    required String fuelType,
    int? engineCc,
  }) {
    final rule = ruleForCode(stateCode);
    final isBike = vehicleCategory.toLowerCase().trim() == 'bike';
    final fuelLower = fuelType.toLowerCase();
    final isElectric = fuelLower.contains('electric') ||
        fuelLower.contains('kwh') ||
        fuelLower == 'ev';
    final isDiesel = fuelLower.contains('diesel');

    final exShowroomRupees = (exShowroomLakh * 100000).round();
    if (exShowroomRupees <= 0) {
      return OnRoadPriceBreakdown(
        stateCode: rule.stateCode,
        stateName: rule.stateName,
        exShowroomLakh: 0,
        exShowroomRupees: 0,
        rtoRoadTaxRupees: 0,
        effectiveRtoPct: 0,
        insuranceRupees: 0,
        tcsRupees: 0,
        regFastagRupees: 0,
        totalOnRoadRupees: 0,
        totalOnRoadLakh: 0,
      );
    }

    double matchSlab(List<TaxSlab> slabs) {
      if (slabs.isEmpty) return 0.0;
      for (final s in slabs) {
        if (exShowroomLakh <= s.maxLakh) return s.ratePct;
      }
      return slabs.last.ratePct;
    }

    double baseRatePct;
    if (isBike) {
      baseRatePct = isElectric ? rule.bikeEvRatePct : matchSlab(rule.bikeIceSlabs);
    } else {
      if (isElectric) {
        baseRatePct = matchSlab(rule.carEvSlabs);
      } else {
        baseRatePct = matchSlab(rule.carPetrolSlabs) +
            (isDiesel ? rule.carDieselSurchargePct : 0.0);
      }
    }

    final baseTax = exShowroomRupees * (baseRatePct / 100.0);
    final cessTax = baseTax * (rule.cessOnTaxPct / 100.0);
    final rtoRoadTaxRupees = (baseTax + cessTax).round();
    final effectiveRtoPct = baseRatePct * (1.0 + rule.cessOnTaxPct / 100.0);

    // IRDAI 3-year TP (4W) / 5-year TP (2W) + 1-year Own Damage (~2.4%)
    final cc = engineCc ?? 0;
    int tpRupees;
    if (isBike) {
      if (isElectric || (cc > 0 && cc <= 75)) {
        tpRupees = 1800;
      } else if (cc <= 150) {
        tpRupees = 3800;
      } else if (cc <= 350) {
        tpRupees = 7500;
      } else {
        tpRupees = 15200;
      }
    } else {
      if (isElectric || (cc > 0 && cc < 1000)) {
        tpRupees = 6500;
      } else if (cc <= 1500) {
        tpRupees = 11500;
      } else {
        tpRupees = 24500;
      }
    }
    final odRupees = (exShowroomRupees * 0.024).round();
    final insuranceRupees = tpRupees + odRupees;

    final tcsRupees =
        exShowroomLakh > 10.0 ? (exShowroomRupees * 0.01).round() : 0;
    final regFastagRupees =
        isBike ? rule.fixedRegHsrp2w : rule.fixedRegHsrp4w;

    final totalOnRoadRupees = exShowroomRupees +
        rtoRoadTaxRupees +
        insuranceRupees +
        tcsRupees +
        regFastagRupees;

    return OnRoadPriceBreakdown(
      stateCode: rule.stateCode,
      stateName: rule.stateName,
      exShowroomLakh: exShowroomLakh,
      exShowroomRupees: exShowroomRupees,
      rtoRoadTaxRupees: rtoRoadTaxRupees,
      effectiveRtoPct: effectiveRtoPct,
      insuranceRupees: insuranceRupees,
      tcsRupees: tcsRupees,
      regFastagRupees: regFastagRupees,
      totalOnRoadRupees: totalOnRoadRupees,
      totalOnRoadLakh: totalOnRoadRupees / 100000.0,
    );
  }

  /// Offline Indian State/UT resolver using tight UT/micro-state boxes +
  /// nearest state-centroid distance within India's geographic bounds.
  String _resolveStateFromLatLng(double lat, double lng) {
    // Outside India -> default to Karnataka
    if (lat < 6.0 || lat > 37.5 || lng < 68.0 || lng > 97.5) {
      return 'KA';
    }
    // Tight boxes for UTs & smaller jurisdictions
    if (lat >= 28.40 && lat <= 28.88 && lng >= 76.84 && lng <= 77.35) return 'DL';
    if (lat >= 30.67 && lat <= 30.80 && lng >= 76.70 && lng <= 76.85) return 'CH';
    if (lat >= 11.85 && lat <= 12.02 && lng >= 79.75 && lng <= 79.88) return 'PY';
    if (lat >= 14.90 && lat <= 15.80 && lng >= 73.68 && lng <= 74.35) return 'GA';
    if (lat >= 27.05 && lat <= 28.15 && lng >= 88.00 && lng <= 88.95) return 'SK';
    if (lat >= 10.00 && lat <= 12.50 && lng >= 71.50 && lng <= 74.00) return 'LD';
    if (lat >= 6.50 && lat <= 13.80 && lng >= 92.00 && lng <= 94.30) return 'AN';
    if (lat >= 20.00 && lat <= 20.48 && lng >= 72.78 && lng <= 73.25) return 'DN';

    // Nearest capital/central centroid for all remaining States & UTs
    const centroids = <String, (double, double)>{
      'KA': (14.52, 75.72),
      'MH': (19.66, 75.30),
      'TN': (11.12, 78.65),
      'TS': (18.11, 79.01),
      'KL': (10.85, 76.27),
      'GJ': (22.25, 71.19),
      'UP': (26.85, 80.94),
      'RJ': (27.02, 74.21),
      'HR': (29.05, 76.08),
      'PB': (31.14, 75.34),
      'MP': (23.47, 77.94),
      'WB': (22.98, 87.85),
      'AP': (15.91, 79.74),
      'BR': (25.09, 85.31),
      'OR': (20.95, 85.09),
      'JH': (23.61, 85.27),
      'CG': (21.27, 81.86),
      'AS': (26.20, 92.93),
      'UK': (30.06, 79.01),
      'HP': (31.10, 77.17),
      'TR': (23.94, 91.98),
      'ML': (25.46, 91.36),
      'MN': (24.66, 93.90),
      'NL': (26.15, 94.56),
      'AR': (28.21, 94.72),
      'MZ': (23.16, 92.93),
      'JK': (33.77, 76.57),
      'LA': (34.15, 77.57),
    };

    var bestCode = 'KA';
    var bestDist = double.infinity;
    for (final entry in centroids.entries) {
      final dLat = lat - entry.value.$1;
      final dLng = lng - entry.value.$2;
      final dist = dLat * dLat + dLng * dLng;
      if (dist < bestDist) {
        bestDist = dist;
        bestCode = entry.key;
      }
    }
    return bestCode;
  }

  static final List<StateRtoRule> _defaultRules = [
    const StateRtoRule(
      stateCode: 'KA',
      stateName: 'Karnataka',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 5, ratePct: 13),
        TaxSlab(maxLakh: 10, ratePct: 14),
        TaxSlab(maxLakh: 20, ratePct: 17),
        TaxSlab(maxLakh: 9999, ratePct: 18),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 5),
        TaxSlab(maxLakh: 25, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 0.5, ratePct: 10),
        TaxSlab(maxLakh: 1.0, ratePct: 12),
        TaxSlab(maxLakh: 9999, ratePct: 18),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 11.0,
    ),
    const StateRtoRule(
      stateCode: 'MH',
      stateName: 'Maharashtra',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 11),
        TaxSlab(maxLakh: 20, ratePct: 12),
        TaxSlab(maxLakh: 9999, ratePct: 13),
      ],
      carDieselSurchargePct: 2.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 10),
        TaxSlab(maxLakh: 2.0, ratePct: 11),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'TN',
      stateName: 'Tamil Nadu',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 13),
        TaxSlab(maxLakh: 20, ratePct: 15),
        TaxSlab(maxLakh: 9999, ratePct: 18),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 10),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'TS',
      stateName: 'Telangana',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 13),
        TaxSlab(maxLakh: 20, ratePct: 15),
        TaxSlab(maxLakh: 9999, ratePct: 18),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 9),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'KL',
      stateName: 'Kerala',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 5, ratePct: 10),
        TaxSlab(maxLakh: 10, ratePct: 12),
        TaxSlab(maxLakh: 15, ratePct: 15),
        TaxSlab(maxLakh: 20, ratePct: 20),
        TaxSlab(maxLakh: 9999, ratePct: 22),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 5)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 10),
        TaxSlab(maxLakh: 2.0, ratePct: 12),
        TaxSlab(maxLakh: 9999, ratePct: 20),
      ],
      bikeEvRatePct: 5.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'GJ',
      stateName: 'Gujarat',
      isUt: false,
      carPetrolSlabs: [TaxSlab(maxLakh: 9999, ratePct: 6)],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 1)],
      bikeIceSlabs: [TaxSlab(maxLakh: 9999, ratePct: 6)],
      bikeEvRatePct: 1.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'UP',
      stateName: 'Uttar Pradesh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'RJ',
      stateName: 'Rajasthan',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 20, ratePct: 10),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      carDieselSurchargePct: 2.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'HR',
      stateName: 'Haryana',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 6, ratePct: 5),
        TaxSlab(maxLakh: 20, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 0.75, ratePct: 4),
        TaxSlab(maxLakh: 2.0, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'PB',
      stateName: 'Punjab',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 15, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'MP',
      stateName: 'Madhya Pradesh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 20, ratePct: 10),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      carDieselSurchargePct: 2.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 4)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 4.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'WB',
      stateName: 'West Bengal',
      isUt: false,
      carPetrolSlabs: [TaxSlab(maxLakh: 9999, ratePct: 10)],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [TaxSlab(maxLakh: 9999, ratePct: 10)],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'AP',
      stateName: 'Andhra Pradesh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 12),
        TaxSlab(maxLakh: 20, ratePct: 14),
        TaxSlab(maxLakh: 9999, ratePct: 18),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 9),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'BR',
      stateName: 'Bihar',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 8, ratePct: 8),
        TaxSlab(maxLakh: 15, ratePct: 10),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 2)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 2.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'OR',
      stateName: 'Odisha',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 5, ratePct: 6),
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 20, ratePct: 10),
        TaxSlab(maxLakh: 9999, ratePct: 12),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'JH',
      stateName: 'Jharkhand',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 15, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 9),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'CG',
      stateName: 'Chhattisgarh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 1.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'AS',
      stateName: 'Assam',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 20, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'UK',
      stateName: 'Uttarakhand',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'HP',
      stateName: 'Himachal Pradesh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'GA',
      stateName: 'Goa',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 6, ratePct: 9),
        TaxSlab(maxLakh: 15, ratePct: 11),
        TaxSlab(maxLakh: 9999, ratePct: 14),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'TR',
      stateName: 'Tripura',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'ML',
      stateName: 'Meghalaya',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'MN',
      stateName: 'Manipur',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'NL',
      stateName: 'Nagaland',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'AR',
      stateName: 'Arunachal Pradesh',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'MZ',
      stateName: 'Mizoram',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'SK',
      stateName: 'Sikkim',
      isUt: false,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    // 8 Union Territories
    const StateRtoRule(
      stateCode: 'DL',
      stateName: 'Delhi',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 4, ratePct: 4),
        TaxSlab(maxLakh: 8, ratePct: 6),
        TaxSlab(maxLakh: 20, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 1.25,
      carEvSlabs: [
        TaxSlab(maxLakh: 30, ratePct: 0),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'CH',
      stateName: 'Chandigarh',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 20, ratePct: 8),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'PY',
      stateName: 'Puducherry',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 3),
        TaxSlab(maxLakh: 9999, ratePct: 5),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'JK',
      stateName: 'Jammu & Kashmir',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 9),
        TaxSlab(maxLakh: 9999, ratePct: 10),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 7),
        TaxSlab(maxLakh: 9999, ratePct: 9),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'LA',
      stateName: 'Ladakh',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 5),
        TaxSlab(maxLakh: 9999, ratePct: 7),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'AN',
      stateName: 'Andaman & Nicobar Islands',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 6),
        TaxSlab(maxLakh: 9999, ratePct: 8),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'DN',
      stateName: 'Dadra & Nagar Haveli and Daman & Diu',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 3),
        TaxSlab(maxLakh: 9999, ratePct: 5),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
    const StateRtoRule(
      stateCode: 'LD',
      stateName: 'Lakshadweep',
      isUt: true,
      carPetrolSlabs: [
        TaxSlab(maxLakh: 10, ratePct: 4),
        TaxSlab(maxLakh: 9999, ratePct: 6),
      ],
      carDieselSurchargePct: 0.0,
      carEvSlabs: [TaxSlab(maxLakh: 9999, ratePct: 0)],
      bikeIceSlabs: [
        TaxSlab(maxLakh: 1.0, ratePct: 3),
        TaxSlab(maxLakh: 9999, ratePct: 5),
      ],
      bikeEvRatePct: 0.0,
      cessOnTaxPct: 0.0,
    ),
  ];
}
