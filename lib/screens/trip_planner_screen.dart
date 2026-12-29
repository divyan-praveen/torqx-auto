import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/catalog_models.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/fuel_price_service.dart';
import '../services/my_garage_service.dart';
import '../services/saved_places_service.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'my_garage_screen.dart';
import 'trip_map_picker_screen.dart';

class _PlaceSuggestion {
  final String name;
  final String subtitle;
  final double lat;
  final double lng;

  const _PlaceSuggestion({
    required this.name,
    required this.subtitle,
    required this.lat,
    required this.lng,
  });

  String get shortLabel =>
      subtitle.isNotEmpty ? '$name, ${subtitle.split(',').first.trim()}' : name;
}

class _RecentPlace {
  final String label;
  final String subtitle;
  final double lat;
  final double lng;
  final String state;

  const _RecentPlace({
    required this.label,
    required this.subtitle,
    required this.lat,
    required this.lng,
    required this.state,
  });

  factory _RecentPlace.fromJson(Map<String, dynamic> json) {
    return _RecentPlace(
      label: (json['label'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      state: (json['state'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'subtitle': subtitle,
        'lat': lat,
        'lng': lng,
        'state': state,
      };
}

class _FavouritePlace {
  final String id;
  final String label;
  final String icon; // 'home' | 'work' | 'star'
  final String address;
  final double lat;
  final double lng;
  final String state;

  const _FavouritePlace({
    required this.id,
    required this.label,
    required this.icon,
    required this.address,
    required this.lat,
    required this.lng,
    this.state = '',
  });
}

enum _DrivingCondition { auto, city, highway, custom }

enum _EvChargingType { home, publicAc, publicDc }

class TripPlannerScreen extends StatefulWidget {
  const TripPlannerScreen({super.key});

  @override
  State<TripPlannerScreen> createState() => _TripPlannerScreenState();
}

class _TripPlannerScreenState extends State<TripPlannerScreen> {
  final MapController _mapController = MapController();

  final TextEditingController _fromController = TextEditingController();
  final TextEditingController _toController = TextEditingController();
  final FocusNode _fromFocusNode = FocusNode();
  final FocusNode _toFocusNode = FocusNode();
  final GlobalKey _routeCardKey = GlobalKey();

  static const String _recentPlacesKey = 'trip_planner_recent_places';
  List<_RecentPlace> _recentPlaces = [];
  List<_FavouritePlace> _favouritePlaces = [];
  bool _activeFieldIsFrom = false;
  final TextEditingController _customMileageController =
      TextEditingController(text: '16.0');
  final TextEditingController _fuelPriceOverrideController =
      TextEditingController();
  final TextEditingController _evEfficiencyController =
      TextEditingController(text: '6.5');
  final TextEditingController _evTariffOverrideController =
      TextEditingController();

  Timer? _fromDebounce;
  Timer? _toDebounce;
  List<_PlaceSuggestion> _fromSuggestions = const [];
  List<_PlaceSuggestion> _toSuggestions = const [];
  bool _searchingFrom = false;
  bool _searchingTo = false;
  bool _fromSearchAttempted = false;
  bool _toSearchAttempted = false;
  bool _fromSearchError = false;
  bool _toSearchError = false;

  LatLng? _startPoint;
  LatLng? _endPoint;
  bool _loadingGps = true;

  // Multi-stop waypoints (up to 8)
  final List<TripLocationPoint?> _stops = [];
  final List<TextEditingController> _stopControllers = [];
  final List<List<_PlaceSuggestion>> _stopSuggestions = [];
  final List<bool> _searchingStops = [];
  final List<bool> _stopSearchAttempted = [];
  final List<bool> _stopSearchError = [];
  final List<Timer?> _stopDebounces = [];

  List<LatLng> _routePoints = const [];
  double _baseDistanceKm = 0;
  double _baseDurationMinutes = 0;
  bool _loadingRoute = false;
  String? _routeError;

  bool _isRoundTrip = false;
  int _passengers = 1;
  bool _isCostRevealed = false;
  final GlobalKey _costCardKey = GlobalKey();

  // State Fuel & EV Tariffs
  List<StateFuelPrice> _states = FuelPriceService.fallbackStates;
  StateFuelPrice _selectedState = FuelPriceService.fallbackStates.firstWhere(
    (s) => s.stateCode == 'KA',
    orElse: () => FuelPriceService.fallbackStates.first,
  );

  // Vehicle & Efficiency State
  GarageVehicle? _selectedGarageVehicle;
  CatalogModel? _selectedModel;
  CatalogVariant? _selectedVariant;
  bool _hasConfirmedCustomEfficiency = false;

  bool get _hasVehicleSelected =>
      _selectedGarageVehicle != null ||
      _selectedModel != null ||
      _hasConfirmedCustomEfficiency;
  String _fuelType = 'Petrol'; // Petrol, Diesel, CNG, Hybrid, Electric
  bool _isTwoWheeler = false;
  double _baseClaimedMileage = 18.0; // km/L or km/kg
  _DrivingCondition _drivingCondition = _DrivingCondition.auto;
  _EvChargingType _evChargingType = _EvChargingType.home;
  bool _includeChargingLoss = true;
  bool _includeFuelBuffer = true;
  String _autoConditionLabel = 'City';
  double _autoMultiplier = 0.75;
  bool _userManuallyPickedState = false;
  LatLng? _lastGpsPoint;

  @override
  void initState() {
    super.initState();
    _fromFocusNode.addListener(_onRouteFieldFocusChanged);
    _toFocusNode.addListener(_onRouteFieldFocusChanged);
    _loadRecentPlaces();
    _loadFavouritePlaces();
    _initData();
  }

  @override
  void dispose() {
    _fromFocusNode.removeListener(_onRouteFieldFocusChanged);
    _toFocusNode.removeListener(_onRouteFieldFocusChanged);
    _fromFocusNode.dispose();
    _toFocusNode.dispose();
    _fromDebounce?.cancel();
    _toDebounce?.cancel();
    for (final t in _stopDebounces) {
      t?.cancel();
    }
    for (final c in _stopControllers) {
      c.dispose();
    }
    _fromController.dispose();
    _toController.dispose();
    _customMileageController.dispose();
    _fuelPriceOverrideController.dispose();
    _evEfficiencyController.dispose();
    _evTariffOverrideController.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    if (!await AuthService.instance.isSignedIn()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please sign in to use Trip Planner'),
        ),
      );
      final ok = await AuthService.instance.ensureSignedIn(context);
      if (!ok) {
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
    }
    final defaultGarage = await MyGarageService.instance.getDefaultVehicle();
    if (mounted && defaultGarage != null) {
      _applyGarageVehicle(defaultGarage);
    }
    final loadedStates = await FuelPriceService.instance.getFuelPrices();
    if (mounted && loadedStates.isNotEmpty) {
      setState(() {
        _states = loadedStates;
        _selectedState = loadedStates.firstWhere(
          (s) => s.stateCode == _selectedState.stateCode,
          orElse: () => loadedStates.first,
        );
      });
    }
    _syncPriceControllers();
    await _detectCurrentLocation();
  }

  Future<String?> _reverseGeocodePhoton(LatLng point) async {
    try {
      final uri = Uri.parse(
        'https://photon.komoot.io/reverse?lat=${point.latitude}&lon=${point.longitude}&lang=en',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final features = (json['features'] as List?) ?? const [];
        if (features.isNotEmpty && features.first is Map) {
          final props = (features.first['properties'] as Map?) ?? const {};
          final name = (props['name'] ??
                  props['city'] ??
                  props['district'] ??
                  props['state'] ??
                  '')
              .toString()
              .trim();
          final city = (props['city'] ?? props['state'] ?? '').toString().trim();
          final label = [
            if (name.isNotEmpty) name,
            if (city.isNotEmpty && city != name) city,
          ].join(', ');
          if (label.isNotEmpty) return label;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _detectCurrentLocation({bool forceStateUpdate = false}) async {
    if (mounted) setState(() => _loadingGps = true);
    LatLng resolved = const LatLng(12.9716, 77.5946);
    bool gotGps = false;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          // 1. Try last known position for instant display
          try {
            final lastKnown = await Geolocator.getLastKnownPosition();
            if (lastKnown != null && mounted) {
              final quickPt = LatLng(lastKnown.latitude, lastKnown.longitude);
              resolved = quickPt;
              gotGps = true;
              _lastGpsPoint = quickPt;
              setState(() {
                _startPoint = quickPt;
                if (_fromController.text.trim().isEmpty) {
                  _fromController.text =
                      '${quickPt.latitude.toStringAsFixed(4)}, ${quickPt.longitude.toStringAsFixed(4)}';
                }
              });
              try {
                _mapController.move(quickPt, 12.0);
              } catch (_) {}
            }
          } catch (_) {}

          // 2. Refresh with high-accuracy current position
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 8),
            ),
          );
          resolved = LatLng(pos.latitude, pos.longitude);
          gotGps = true;
          _lastGpsPoint = resolved;
        }
      }
    } catch (_) {}

    final areaLabel = gotGps ? await _reverseGeocodePhoton(resolved) : null;
    final detectedState =
        await FuelPriceService.instance.resolveStateFromCoordinates(
      resolved.latitude,
      resolved.longitude,
    );

    if (!mounted) return;
    setState(() {
      _startPoint = resolved;
      _fromController.text = areaLabel ??
          (gotGps ? 'My Current Location' : 'Bengaluru (Default)');
      if (forceStateUpdate || !_userManuallyPickedState) {
        _selectedState = detectedState;
      }
      _loadingGps = false;
    });
    _syncPriceControllers();
    if (_endPoint != null) {
      await _fetchOsrmRoute();
    } else {
      try {
        _mapController.move(resolved, 12.0);
      } catch (_) {}
    }
  }

  void _syncPriceControllers() {
    final unitPrice = _currentFuelUnitPriceFromState();
    _fuelPriceOverrideController.text = unitPrice.toStringAsFixed(2);
    final evTariff = _currentEvTariffFromState();
    _evTariffOverrideController.text = evTariff.toStringAsFixed(2);
  }

  double _currentFuelUnitPriceFromState() {
    switch (_fuelType) {
      case 'Diesel':
        return _selectedState.dieselPrice;
      case 'CNG':
        return _selectedState.cngPrice;
      case 'Petrol':
      case 'Hybrid':
      default:
        return _selectedState.petrolPrice;
    }
  }

  double _currentEvTariffFromState() {
    switch (_evChargingType) {
      case _EvChargingType.home:
        return _selectedState.evHomeKwh;
      case _EvChargingType.publicAc:
        return _selectedState.evPublicAcKwh;
      case _EvChargingType.publicDc:
        return _selectedState.evPublicDcKwh;
    }
  }

  void _onSearchQueryChanged(String query, {required bool isFrom}) {
    final debounce = isFrom ? _fromDebounce : _toDebounce;
    debounce?.cancel();

    final trimmed = query.trim();
    if (trimmed.length < 2 || trimmed == 'My Current Location') {
      setState(() {
        if (isFrom) {
          _fromSuggestions = const [];
          _searchingFrom = false;
          _fromSearchAttempted = false;
          _fromSearchError = false;
        } else {
          _toSuggestions = const [];
          _searchingTo = false;
          _toSearchAttempted = false;
          _toSearchError = false;
        }
      });
      return;
    }

    final timer = Timer(const Duration(milliseconds: 320), () {
      _searchPhoton(trimmed, isFrom: isFrom);
    });
    if (isFrom) {
      _fromDebounce = timer;
    } else {
      _toDebounce = timer;
    }
  }

  Future<void> _searchPhoton(String query, {required bool isFrom}) async {
    if (!mounted) return;
    setState(() {
      if (isFrom) {
        _searchingFrom = true;
        _fromSearchError = false;
      } else {
        _searchingTo = true;
        _toSearchError = false;
      }
    });

    try {
      final biasLat = (_startPoint?.latitude ?? 12.9716).toStringAsFixed(4);
      final biasLng = (_startPoint?.longitude ?? 77.5946).toStringAsFixed(4);
      final uri = Uri.parse(
        'https://photon.komoot.io/api/?q=${Uri.encodeQueryComponent(query)}&limit=6&lang=en&lat=$biasLat&lon=$biasLng',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final features = (json['features'] as List?) ?? const [];
        final results = features
            .whereType<Map>()
            .map((f) {
              final props = (f['properties'] as Map?) ?? const {};
              final countryCode =
                  props['countrycode']?.toString().toUpperCase();
              if (countryCode != null &&
                  countryCode.isNotEmpty &&
                  countryCode != 'IN') {
                return null;
              }
              final geom = (f['geometry'] as Map?) ?? const {};
              final coords = (geom['coordinates'] as List?) ?? const [];
              if (coords.length < 2) return null;
              final lng = (coords[0] as num?)?.toDouble();
              final lat = (coords[1] as num?)?.toDouble();
              if (lat == null || lng == null) return null;

              final name = (props['name'] ??
                      props['city'] ??
                      props['district'] ??
                      props['state'] ??
                      query)
                  .toString()
                  .trim();
              final subParts = <String>[
                if (props['city'] != null &&
                    props['city'].toString() != name)
                  props['city'].toString(),
                if (props['district'] != null &&
                    props['district'].toString() != name &&
                    props['district'].toString() != props['city']?.toString())
                  props['district'].toString(),
                if (props['state'] != null) props['state'].toString(),
                if (props['postcode'] != null) props['postcode'].toString(),
              ];
              return _PlaceSuggestion(
                name: name,
                subtitle: subParts.join(', '),
                lat: lat,
                lng: lng,
              );
            })
            .whereType<_PlaceSuggestion>()
            .toList();
        if (!mounted) return;
        setState(() {
          if (isFrom) {
            _fromSuggestions = results;
            _searchingFrom = false;
            _fromSearchAttempted = true;
            _fromSearchError = false;
          } else {
            _toSuggestions = results;
            _searchingTo = false;
            _toSearchAttempted = true;
            _toSearchError = false;
          }
        });
        return;
      }
      throw Exception('Photon HTTP ${res.statusCode}');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (isFrom) {
          _fromSuggestions = const [];
          _searchingFrom = false;
          _fromSearchAttempted = true;
          _fromSearchError = true;
        } else {
          _toSuggestions = const [];
          _searchingTo = false;
          _toSearchAttempted = true;
          _toSearchError = true;
        }
      });
    }
  }

  void _onRouteFieldFocusChanged() {
    if (!mounted) return;
    if (_fromFocusNode.hasFocus) {
      _activeFieldIsFrom = true;
    } else if (_toFocusNode.hasFocus) {
      _activeFieldIsFrom = false;
    }
    setState(() {});
    if (_fromFocusNode.hasFocus || _toFocusNode.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (!mounted) return;
          final ctx = _routeCardKey.currentContext;
          if (ctx != null && ctx.mounted) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: 0.02,
            );
          }
        });
      });
    }
  }

  Future<void> _loadRecentPlaces() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recentPlacesKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as List;
      final loaded = decoded
          .whereType<Map>()
          .map((e) => _RecentPlace.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.label.trim().isNotEmpty)
          .take(8)
          .toList();
      if (mounted) {
        setState(() => _recentPlaces = loaded);
      }
    } catch (_) {}
  }

  Future<void> _persistRecentPlaces(List<_RecentPlace> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _recentPlacesKey,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _saveRecentPlace({
    required String label,
    String subtitle = '',
    required double lat,
    required double lng,
    String state = '',
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) return;
    final normLabel = cleanLabel.toLowerCase();
    final roundLat = lat.toStringAsFixed(3);
    final roundLng = lng.toStringAsFixed(3);

    final updated = List<_RecentPlace>.from(_recentPlaces)
      ..removeWhere(
        (p) =>
            p.label.trim().toLowerCase() == normLabel ||
            (p.lat.toStringAsFixed(3) == roundLat &&
                p.lng.toStringAsFixed(3) == roundLng),
      );
    updated.insert(
      0,
      _RecentPlace(
        label: cleanLabel,
        subtitle: subtitle.trim(),
        lat: lat,
        lng: lng,
        state: state.trim(),
      ),
    );
    final capped = updated.take(8).toList();
    if (mounted) {
      setState(() => _recentPlaces = capped);
    }
    await _persistRecentPlaces(capped);
  }

  Future<void> _removeRecentPlace(int index) async {
    if (index < 0 || index >= _recentPlaces.length) return;
    final updated = List<_RecentPlace>.from(_recentPlaces)..removeAt(index);
    setState(() => _recentPlaces = updated);
    await _persistRecentPlaces(updated);
  }

  Future<void> _clearRecentPlaces() async {
    setState(() => _recentPlaces = []);
    await _persistRecentPlaces(const []);
  }

  Future<void> _loadFavouritePlaces() async {
    final local = await SavedPlacesService.instance.getLocalPlaces();
    if (mounted && local.isNotEmpty) {
      setState(() {
        _favouritePlaces = local
            .map(
              (p) => _FavouritePlace(
                id: p.id,
                label: p.label,
                icon: p.icon,
                address: p.address,
                lat: p.lat,
                lng: p.lng,
                state: p.state,
              ),
            )
            .toList();
      });
    }

    // Sync with TiDB Cloud when signed in (plus My Garage vehicles)
    unawaited(MyGarageService.instance.syncFromCloud());
    final synced = await SavedPlacesService.instance.syncFromCloud();
    if (mounted) {
      setState(() {
        _favouritePlaces = synced
            .map(
              (p) => _FavouritePlace(
                id: p.id,
                label: p.label,
                icon: p.icon,
                address: p.address,
                lat: p.lat,
                lng: p.lng,
                state: p.state,
              ),
            )
            .toList();
      });
    }
  }

  Future<void> _persistFavouritePlaces(List<_FavouritePlace> items) async {
    await SavedPlacesService.instance.saveLocalPlaces(
      items
          .map(
            (p) => SavedPlace(
              id: p.id,
              label: p.label,
              icon: p.icon,
              address: p.address,
              lat: p.lat,
              lng: p.lng,
              state: p.state,
            ),
          )
          .toList(),
    );
  }

  _FavouritePlace? _findFavouriteForCoords(double lat, double lng) {
    final rLat = lat.toStringAsFixed(3);
    final rLng = lng.toStringAsFixed(3);
    for (final p in _favouritePlaces) {
      if (p.lat.toStringAsFixed(3) == rLat &&
          p.lng.toStringAsFixed(3) == rLng) {
        return p;
      }
    }
    return null;
  }

  Future<void> _saveFavouritePlace({
    String? id,
    required String label,
    required String icon,
    required String address,
    required double lat,
    required double lng,
    String state = '',
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) return;
    final cleanIcon = (icon == 'home' || icon == 'work') ? icon : 'star';
    final normLabel = cleanLabel.toLowerCase();

    final removedIds = <String>[];
    final updated = List<_FavouritePlace>.from(_favouritePlaces)
      ..removeWhere((p) {
        final match = (id != null && p.id == id) ||
            (cleanIcon == 'home' && p.icon == 'home') ||
            (cleanIcon == 'work' && p.icon == 'work') ||
            p.label.trim().toLowerCase() == normLabel;
        if (match) removedIds.add(p.id);
        return match;
      });

    final entry = _FavouritePlace(
      id: id ??
          '${cleanIcon}_${DateTime.now().microsecondsSinceEpoch}',
      label: cleanLabel,
      icon: cleanIcon,
      address: address.trim().isNotEmpty ? address.trim() : cleanLabel,
      lat: lat,
      lng: lng,
      state: state.trim(),
    );

    if (cleanIcon == 'home') {
      updated.insert(0, entry);
    } else if (cleanIcon == 'work') {
      final homeIdx = updated.indexWhere((p) => p.icon == 'home');
      updated.insert(homeIdx >= 0 ? homeIdx + 1 : 0, entry);
    } else {
      updated.add(entry);
    }

    if (mounted) {
      setState(() => _favouritePlaces = updated);
    }
    await _persistFavouritePlaces(updated);

    for (final oldId in removedIds) {
      if (oldId != entry.id) {
        unawaited(SavedPlacesService.instance.deletePlaceFromCloud(oldId));
      }
    }
    unawaited(
      SavedPlacesService.instance.upsertPlaceToCloud(
        SavedPlace(
          id: entry.id,
          label: entry.label,
          icon: entry.icon,
          address: entry.address,
          lat: entry.lat,
          lng: entry.lng,
          state: entry.state,
        ),
      ),
    );
  }

  Future<void> _removeFavouritePlace(String id) async {
    final updated = List<_FavouritePlace>.from(_favouritePlaces)
      ..removeWhere((p) => p.id == id);
    if (mounted) {
      setState(() => _favouritePlaces = updated);
    }
    await _persistFavouritePlaces(updated);
    unawaited(SavedPlacesService.instance.deletePlaceFromCloud(id));
  }

  Future<void> _selectFavouritePlace(
    _FavouritePlace place, {
    bool? isFromOverride,
  }) async {
    FocusScope.of(context).unfocus();
    final isFrom = isFromOverride ?? _activeFieldIsFrom;
    final coords = LatLng(place.lat, place.lng);
    final displayText = place.address.isNotEmpty ? place.address : place.label;

    if (isFrom) {
      setState(() {
        _startPoint = coords;
        _fromController.text = displayText;
        _fromSuggestions = const [];
        _fromSearchAttempted = false;
        _fromSearchError = false;
      });
      final state = await FuelPriceService.instance.resolveStateFromCoordinates(
        coords.latitude,
        coords.longitude,
      );
      if (mounted && !_userManuallyPickedState) {
        setState(() => _selectedState = state);
        _syncPriceControllers();
      }
    } else {
      setState(() {
        _endPoint = coords;
        _toController.text = displayText;
        _toSuggestions = const [];
        _toSearchAttempted = false;
        _toSearchError = false;
        _isCostRevealed = false;
      });
    }

    if (_startPoint != null && _endPoint != null) {
      await _fetchOsrmRoute();
    }
  }

  Future<void> _openSaveFavouriteSheet({
    required String address,
    required double lat,
    required double lng,
    String state = '',
  }) async {
    FocusScope.of(context).unfocus();
    final existing = _findFavouriteForCoords(lat, lng);
    String selectedType = existing?.icon ?? 'star';
    final labelCtrl = TextEditingController(
      text: existing != null
          ? existing.label
          : (address.split(',').first.trim()),
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: Color(0xFFF59E0B),
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          existing != null
                              ? 'Update Saved Place'
                              : 'Save to My Places',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                      ),
                      if (existing != null)
                        TextButton.icon(
                          onPressed: () async {
                            await _removeFavouritePlace(existing.id);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: Color(0xFFDC2626),
                          ),
                          label: const Text(
                            'Remove',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('🏠 Home'),
                        selected: selectedType == 'home',
                        onSelected: (_) => setSheetState(() {
                          selectedType = 'home';
                          labelCtrl.text = 'Home';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('🏢 Work'),
                        selected: selectedType == 'work',
                        onSelected: (_) => setSheetState(() {
                          selectedType = 'work';
                          labelCtrl.text = 'Work';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('⭐ Custom'),
                        selected: selectedType == 'star',
                        onSelected: (_) => setSheetState(() {
                          selectedType = 'star';
                          if (labelCtrl.text == 'Home' ||
                              labelCtrl.text == 'Work') {
                            labelCtrl.text = address.split(',').first.trim();
                          }
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    enabled: selectedType == 'star',
                    decoration: InputDecoration(
                      labelText: 'Place Label',
                      hintText: 'e.g. Garage, Parents, Gym',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final chosenLabel = selectedType == 'home'
                            ? 'Home'
                            : (selectedType == 'work'
                                ? 'Work'
                                : labelCtrl.text.trim());
                        if (chosenLabel.isEmpty) return;
                        String resolvedState = state;
                        if (resolvedState.isEmpty) {
                          final s = await FuelPriceService.instance
                              .resolveStateFromCoordinates(lat, lng);
                          resolvedState = s.stateName;
                        }
                        await _saveFavouritePlace(
                          id: existing?.id,
                          label: chosenLabel,
                          icon: selectedType,
                          address: address,
                          lat: lat,
                          lng: lng,
                          state: resolvedState,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0038A8),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Save Place',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    labelCtrl.dispose();
  }

  Future<void> _openAddOrSetPlaceSheet({
    String? presetLabel,
    String? presetIcon,
  }) async {
    FocusScope.of(context).unfocus();
    String selectedIcon = presetIcon ?? 'star';
    final labelCtrl = TextEditingController(text: presetLabel ?? '');
    final searchCtrl = TextEditingController();
    List<_PlaceSuggestion> hits = const [];
    bool searching = false;
    Timer? debounce;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> runSearch(String q) async {
              if (q.trim().length < 2) {
                setSheetState(() {
                  hits = const [];
                  searching = false;
                });
                return;
              }
              setSheetState(() => searching = true);
              try {
                final bias = _startPoint ?? const LatLng(20.5937, 78.9629);
                final uri = Uri.parse(
                  'https://photon.komoot.io/api/?q=${Uri.encodeQueryComponent(q.trim())}&limit=6&lang=en&lat=${bias.latitude.toStringAsFixed(4)}&lon=${bias.longitude.toStringAsFixed(4)}',
                );
                final res = await http
                    .get(
                      uri,
                      headers: const {
                        'User-Agent': 'TorqXAuto-TripPlanner/1.0',
                      },
                    )
                    .timeout(const Duration(seconds: 8));
                if (res.statusCode == 200) {
                  final json = jsonDecode(res.body) as Map<String, dynamic>;
                  final features = (json['features'] as List?) ?? const [];
                  final parsed = features
                      .whereType<Map>()
                      .map((f) {
                        final props = (f['properties'] as Map?) ?? const {};
                        final cc =
                            props['countrycode']?.toString().toUpperCase();
                        if (cc != null && cc.isNotEmpty && cc != 'IN') {
                          return null;
                        }
                        final coords =
                            ((f['geometry'] as Map?)?['coordinates'] as List?) ??
                                const [];
                        if (coords.length < 2) return null;
                        final lng = (coords[0] as num?)?.toDouble();
                        final lat = (coords[1] as num?)?.toDouble();
                        if (lat == null || lng == null) return null;
                        final name = (props['name'] ??
                                props['city'] ??
                                props['district'] ??
                                props['state'] ??
                                q)
                            .toString()
                            .trim();
                        final sub = [
                          if (props['city'] != null &&
                              props['city'].toString() != name)
                            props['city'].toString(),
                          if (props['state'] != null) props['state'].toString(),
                        ].join(', ');
                        return _PlaceSuggestion(
                          name: name,
                          subtitle: sub,
                          lat: lat,
                          lng: lng,
                        );
                      })
                      .whereType<_PlaceSuggestion>()
                      .toList();
                  if (ctx.mounted) {
                    setSheetState(() {
                      hits = parsed;
                      searching = false;
                    });
                  }
                  return;
                }
              } catch (_) {}
              if (ctx.mounted) setSheetState(() => searching = false);
            }

            Future<void> commitPlace(
              String address,
              double lat,
              double lng,
            ) async {
              final chosenLabel = presetLabel ??
                  (selectedIcon == 'home'
                      ? 'Home'
                      : (selectedIcon == 'work'
                          ? 'Work'
                          : (labelCtrl.text.trim().isNotEmpty
                              ? labelCtrl.text.trim()
                              : address.split(',').first.trim())));
              final s = await FuelPriceService.instance
                  .resolveStateFromCoordinates(lat, lng);
              await _saveFavouritePlace(
                label: chosenLabel,
                icon: selectedIcon,
                address: address,
                lat: lat,
                lng: lng,
                state: s.stateName,
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('$chosenLabel saved to My Places'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            }

            final sheetTitle = presetLabel != null
                ? 'Set $presetLabel Location'
                : 'Add Favourite Place';

            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sheetTitle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (presetLabel == null) ...[
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('🏠 Home'),
                          selected: selectedIcon == 'home',
                          onSelected: (_) => setSheetState(() {
                            selectedIcon = 'home';
                            labelCtrl.text = 'Home';
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('🏢 Work'),
                          selected: selectedIcon == 'work',
                          onSelected: (_) => setSheetState(() {
                            selectedIcon = 'work';
                            labelCtrl.text = 'Work';
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('⭐ Custom'),
                          selected: selectedIcon == 'star',
                          onSelected: (_) => setSheetState(() {
                            selectedIcon = 'star';
                            if (labelCtrl.text == 'Home' ||
                                labelCtrl.text == 'Work') {
                              labelCtrl.clear();
                            }
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: labelCtrl,
                      enabled: selectedIcon == 'star',
                      decoration: InputDecoration(
                        labelText: 'Label (e.g. Garage, Parents)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    onChanged: (v) {
                      debounce?.cancel();
                      debounce = Timer(
                        const Duration(milliseconds: 300),
                        () => runSearch(v),
                      );
                    },
                    decoration: InputDecoration(
                      labelText: 'Search address or area',
                      hintText: 'Type at least 2 characters...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: IconButton(
                        tooltip: 'Pick on Map',
                        icon: const Icon(
                          Icons.add_location_alt_outlined,
                          color: Color(0xFF0038A8),
                        ),
                        onPressed: () async {
                          final picked = await Navigator.of(ctx)
                              .push<TripLocationPoint>(
                            MaterialPageRoute(
                              builder: (_) => TripMapPickerScreen(
                                isRouteView: false,
                                title: sheetTitle,
                                initialCenter: _startPoint,
                              ),
                            ),
                          );
                          if (picked != null) {
                            await commitPlace(
                              picked.label,
                              picked.coords.latitude,
                              picked.coords.longitude,
                            );
                          }
                        },
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                  if (searching)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (hits.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: hits.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: Color(0xFFF1F5F9)),
                        itemBuilder: (_, i) {
                          final hit = hits[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.location_on_outlined,
                              size: 18,
                              color: Color(0xFF0038A8),
                            ),
                            title: Text(
                              hit.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: hit.subtitle.isNotEmpty
                                ? Text(
                                    hit.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11.5),
                                  )
                                : null,
                            onTap: () => commitPlace(
                              hit.shortLabel,
                              hit.lat,
                              hit.lng,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
    debounce?.cancel();
    labelCtrl.dispose();
    searchCtrl.dispose();
  }

  Future<void> _selectRecentPlace(
    _RecentPlace recent, {
    required bool isFrom,
  }) async {
    FocusScope.of(context).unfocus();
    final coords = LatLng(recent.lat, recent.lng);
    if (isFrom) {
      setState(() {
        _startPoint = coords;
        _fromController.text = recent.label;
        _fromSuggestions = const [];
        _fromSearchAttempted = false;
        _fromSearchError = false;
      });
      final state = await FuelPriceService.instance.resolveStateFromCoordinates(
        coords.latitude,
        coords.longitude,
      );
      if (mounted && !_userManuallyPickedState) {
        setState(() => _selectedState = state);
        _syncPriceControllers();
      }
      await _saveRecentPlace(
        label: recent.label,
        subtitle: recent.subtitle,
        lat: recent.lat,
        lng: recent.lng,
        state: state.stateName,
      );
    } else {
      setState(() {
        _endPoint = coords;
        _toController.text = recent.label;
        _toSuggestions = const [];
        _toSearchAttempted = false;
        _toSearchError = false;
        _isCostRevealed = false;
      });
      await _saveRecentPlace(
        label: recent.label,
        subtitle: recent.subtitle,
        lat: recent.lat,
        lng: recent.lng,
        state: recent.state,
      );
    }

    if (_startPoint != null && _endPoint != null) {
      await _fetchOsrmRoute();
    }
  }

  Future<void> _selectPlace(
    _PlaceSuggestion place, {
    required bool isFrom,
  }) async {
    FocusScope.of(context).unfocus();
    final coords = LatLng(place.lat, place.lng);
    final shortName = place.shortLabel;

    if (isFrom) {
      setState(() {
        _startPoint = coords;
        _fromController.text = shortName;
        _fromSuggestions = const [];
        _fromSearchAttempted = false;
        _fromSearchError = false;
      });
      final state = await FuelPriceService.instance.resolveStateFromCoordinates(
        coords.latitude,
        coords.longitude,
      );
      if (mounted && !_userManuallyPickedState) {
        setState(() => _selectedState = state);
        _syncPriceControllers();
      }
      await _saveRecentPlace(
        label: shortName,
        subtitle: place.subtitle,
        lat: coords.latitude,
        lng: coords.longitude,
        state: state.stateName,
      );
    } else {
      setState(() {
        _endPoint = coords;
        _toController.text = shortName;
        _toSuggestions = const [];
        _toSearchAttempted = false;
        _toSearchError = false;
        _isCostRevealed = false;
      });
      await _saveRecentPlace(
        label: shortName,
        subtitle: place.subtitle,
        lat: coords.latitude,
        lng: coords.longitude,
      );
    }

    if (_startPoint != null && _endPoint != null) {
      await _fetchOsrmRoute();
    }
  }

  Future<void> _fetchOsrmRoute() async {
    final start = _startPoint;
    final end = _endPoint;
    if (start == null || end == null) return;

    final validStops = _stops.whereType<TripLocationPoint>().toList();
    final waypoints = <LatLng>[
      start,
      ...validStops.map((s) => s.coords),
      end,
    ];

    setState(() {
      _loadingRoute = true;
      _routeError = null;
    });

    try {
      final coordStr =
          waypoints.map((c) => '${c.longitude},${c.latitude}').join(';');
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$coordStr?overview=full&geometries=geojson&steps=true',
      );
      final res = await http.get(url).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = json['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final route = routes.first as Map<String, dynamic>;
          final distanceMeters = (route['distance'] as num?)?.toDouble() ?? 0;
          final durationSeconds = (route['duration'] as num?)?.toDouble() ?? 0;
          final geom = route['geometry'] as Map<String, dynamic>?;
          final coordsRaw = (geom?['coordinates'] as List?) ?? const [];
          final pts = coordsRaw
              .whereType<List>()
              .where((c) => c.length >= 2)
              .map(
                (c) => LatLng(
                  (c[1] as num).toDouble(),
                  (c[0] as num).toDouble(),
                ),
              )
              .toList();

          String autoLabel = 'City';
          double autoMult = 0.75;
          if (distanceMeters > 0) {
            final oneWayKm = distanceMeters / 1000.0;
            final avgSpeedKmh = durationSeconds > 0
                ? (distanceMeters / durationSeconds) * 3.6
                : 0.0;

            double highwayDistM = 0.0;
            final legs = (route['legs'] as List?) ?? const [];
            for (final leg in legs) {
              if (leg is! Map) continue;
              final steps = (leg['steps'] as List?) ?? const [];
              for (final step in steps) {
                if (step is! Map) continue;
                final stepDist = (step['distance'] as num?)?.toDouble() ?? 0.0;
                final name = (step['name'] ?? '').toString().toUpperCase();
                final ref = (step['ref'] ?? '').toString().toUpperCase();
                final combined = '$name $ref';
                if (combined.contains('NH') ||
                    combined.contains('NE') ||
                    combined.contains('EXPRESSWAY') ||
                    combined.contains('HIGHWAY') ||
                    combined.contains('SH ')) {
                  highwayDistM += stepDist;
                }
              }
            }
            final highwayShare = highwayDistM / distanceMeters;
            if ((oneWayKm >= 30 && avgSpeedKmh >= 48) ||
                highwayShare >= 0.45) {
              autoLabel = 'Highway';
              autoMult = 0.90;
            } else {
              autoLabel = 'City';
              autoMult = 0.75;
            }
          }

          if (!mounted) return;
          setState(() {
            _routePoints = pts.isNotEmpty ? pts : waypoints;
            _baseDistanceKm = distanceMeters / 1000.0;
            _baseDurationMinutes = durationSeconds / 60.0;
            _loadingRoute = false;
            _autoConditionLabel = autoLabel;
            _autoMultiplier = autoMult;
          });
          _fitCameraToRoute();
          return;
        }
      }
      throw Exception('No route found');
    } catch (_) {
      // Fallback to straight-line estimate if OSRM is unreachable
      double totalKm = 0;
      for (int i = 0; i < waypoints.length - 1; i++) {
        totalKm +=
            const Distance().as(LengthUnit.Kilometer, waypoints[i], waypoints[i + 1]);
      }
      if (!mounted) return;
      setState(() {
        _routePoints = waypoints;
        _baseDistanceKm = totalKm * 1.18;
        _baseDurationMinutes = (_baseDistanceKm / 55.0) * 60.0;
        _loadingRoute = false;
        _routeError = 'Showing estimated route (OSRM unavailable)';
      });
      _fitCameraToRoute();
    }
  }

  void _fitCameraToRoute() {
    final pts = _routePoints.isNotEmpty
        ? _routePoints
        : [
            ?_startPoint,
            ?_endPoint,
          ];
    if (pts.length < 2) return;
    try {
      final bounds = LatLngBounds.fromPoints(pts);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(42),
        ),
      );
    } catch (_) {}
  }

  String _detectFuelCategory(String raw) =>
      CatalogEfficiencyResolver.normalizeFuelCategory(raw);

  void _applyGarageVehicle(GarageVehicle gv) {
    final isTwoW = gv.vehicleCategory == 'bike';
    final normalizedFuel = _detectFuelCategory(gv.fuelType);
    final eff = gv.customMileage ??
        CatalogEfficiencyResolver.smartBaselineEfficiency(
          vehicleCategory: gv.vehicleCategory,
          fuelType: normalizedFuel,
          modelName: gv.displayTitle,
        );
    setState(() {
      _selectedGarageVehicle = gv;
      _selectedModel = null;
      _selectedVariant = null;
      _isTwoWheeler = isTwoW;
      _fuelType = normalizedFuel;
      _baseClaimedMileage = eff;
      _customMileageController.text = eff.toStringAsFixed(1);
      _evEfficiencyController.text = eff.toStringAsFixed(1);
      _isCostRevealed = false;
    });
    _syncPriceControllers();
  }

  double _deriveCatalogEfficiency(
    CatalogModel model,
    CatalogVariant? variant,
    String detectedFuel,
  ) {
    final extracted = CatalogEfficiencyResolver.extractCatalogEfficiency(
      model,
      variant,
      detectedFuel,
    );
    if (extracted != null && extracted > 0) return extracted;
    return CatalogEfficiencyResolver.smartBaselineEfficiency(
      vehicleCategory: model.vehicleCategory,
      fuelType: detectedFuel,
      modelName: model.displayTitle,
    );
  }

  void _applyVehicleSelection(CatalogModel model, CatalogVariant? variant) {
    final isTwoW = model.vehicleCategory == 'bike';
    final rawFuel = variant?.fuelType ??
        (model.fuelTypes.isNotEmpty ? model.fuelTypes.first : 'Petrol');
    final detectedFuel = _detectFuelCategory(rawFuel);
    final eff = _deriveCatalogEfficiency(model, variant, detectedFuel);

    setState(() {
      _selectedGarageVehicle = null;
      _selectedModel = model;
      _selectedVariant = variant;
      _isTwoWheeler = isTwoW;
      _fuelType = detectedFuel;
      _baseClaimedMileage = eff;
      _customMileageController.text =
          (_baseClaimedMileage * 0.90).toStringAsFixed(1);
      _evEfficiencyController.text = eff.toStringAsFixed(1);
      _isCostRevealed = false;
    });
    _syncPriceControllers();
  }

  Future<void> _openVehiclePickerSheet() async {
    String category = _isTwoWheeler ? 'bike' : 'car';
    String query = '';
    List<GarageVehicle> garageVehicles =
        await MyGarageService.instance.getVehicles();
    List<CatalogModel> results = await CatalogDbService.instance.searchModels(
      query: '',
      category: category,
      limit: 25,
    );
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> reloadCatalog() async {
              final list = await CatalogDbService.instance.searchModels(
                query: query,
                category: category,
                limit: 25,
              );
              if (ctx.mounted) {
                setSheetState(() => results = list);
              }
            }

            Future<void> reloadGarage() async {
              final g = await MyGarageService.instance.getVehicles();
              if (ctx.mounted) {
                setSheetState(() => garageVehicles = g);
              }
            }

            return DefaultTabController(
              length: 2,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.78,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Pick a Vehicle',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const TabBar(
                        labelColor: Color(0xFF0038A8),
                        unselectedLabelColor: Color(0xFF64748B),
                        indicatorColor: Color(0xFF0038A8),
                        labelStyle: TextStyle(fontWeight: FontWeight.w700),
                        tabs: [
                          Tab(text: 'My Garage'),
                          Tab(text: 'Search Vehicles'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: TabBarView(
                          children: [
                            // Tab 1: My Garage
                            Column(
                              children: [
                                Expanded(
                                  child: garageVehicles.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'No saved vehicles yet.\nAdd a vehicle to My Garage for 1-tap trips.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: Color(0xFF64748B),
                                              fontSize: 13,
                                            ),
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: garageVehicles.length,
                                          separatorBuilder: (_, _) =>
                                              const Divider(height: 1),
                                          itemBuilder: (_, idx) {
                                            final gv = garageVehicles[idx];
                                            final isSelected =
                                                _selectedGarageVehicle?.id ==
                                                    gv.id;
                                            return ListTile(
                                              leading: Container(
                                                width: 56,
                                                height: 44,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF8FAFC),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFFE2E8F0),
                                                  ),
                                                ),
                                                clipBehavior: Clip.antiAlias,
                                                child: (gv.cardImageUrl ?? '')
                                                        .isNotEmpty
                                                    ? CachedNetworkImage(
                                                        imageUrl:
                                                            gv.cardImageUrl!,
                                                        width: 56,
                                                        height: 44,
                                                        fit: BoxFit.contain,
                                                        errorWidget: (_, _, _) =>
                                                            Icon(
                                                          gv.vehicleCategory ==
                                                                  'bike'
                                                              ? Icons
                                                                  .two_wheeler_rounded
                                                              : Icons
                                                                  .directions_car_rounded,
                                                          color: const Color(
                                                            0xFF0038A8,
                                                          ),
                                                        ),
                                                      )
                                                    : Icon(
                                                        gv.vehicleCategory ==
                                                                'bike'
                                                            ? Icons
                                                                .two_wheeler_rounded
                                                            : Icons
                                                                .directions_car_rounded,
                                                        color: const Color(
                                                          0xFF0038A8,
                                                        ),
                                                      ),
                                              ),
                                              title: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      gv.displayTitle,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontSize: 14,
                                                      ),
                                                    ),
                                                  ),
                                                  if (gv.isDefault) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 1,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFFEFF6FF,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: const Text(
                                                        'Default',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              Color(0xFF0038A8),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              subtitle: Text(
                                                '${gv.fuelType}${gv.customMileage != null ? ' • ${gv.customMileage!.toStringAsFixed(1)} ${gv.efficiencyUnit}' : ''}${gv.variantName != null ? ' • ${gv.variantName}' : ''}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                              trailing: isSelected
                                                  ? const Icon(
                                                      Icons
                                                          .check_circle_rounded,
                                                      color: Color(0xFF0038A8),
                                                    )
                                                  : const Icon(
                                                      Icons
                                                          .chevron_right_rounded,
                                                    ),
                                              onTap: () {
                                                _applyGarageVehicle(gv);
                                                Navigator.of(sheetCtx).pop();
                                              },
                                            );
                                          },
                                        ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const MyGarageScreen(),
                                        ),
                                      );
                                      await reloadGarage();
                                    },
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Add Vehicle'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF0038A8),
                                      side: const BorderSide(
                                        color: Color(0xFF0038A8),
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // Tab 2: Search Vehicles
                            Column(
                              children: [
                                Row(
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Cars'),
                                      selected: category == 'car',
                                      onSelected: (_) {
                                        category = 'car';
                                        reloadCatalog();
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: const Text('Bikes'),
                                      selected: category == 'bike',
                                      onSelected: (_) {
                                        category = 'bike';
                                        reloadCatalog();
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  decoration: InputDecoration(
                                    hintText:
                                        'Search brand or model (e.g. Nexon, Creta)',
                                    prefixIcon:
                                        const Icon(Icons.search_rounded),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                  ),
                                  onChanged: (val) {
                                    query = val;
                                    reloadCatalog();
                                  },
                                ),
                                const SizedBox(height: 8),
                                Expanded(
                                  child: results.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'No matching vehicles found.',
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: results.length,
                                          separatorBuilder: (_, _) =>
                                              const Divider(height: 1),
                                          itemBuilder: (_, idx) {
                                            final m = results[idx];
                                            final isSaved = garageVehicles.any(
                                              (g) => g.catalogModelId == m.id,
                                            );
                                            return ListTile(
                                              title: Text(
                                                m.displayTitle,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              subtitle: Text(
                                                '${m.fuelTypes.join(', ')}${m.bestMileageDisplay != null ? ' • ${m.bestMileageDisplay}' : ''}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                              trailing: IconButton(
                                                tooltip: 'Save to My Garage',
                                                icon: Icon(
                                                  isSaved
                                                      ? Icons.bookmark_rounded
                                                      : Icons
                                                          .bookmark_border_rounded,
                                                  color: const Color(
                                                    0xFF0038A8,
                                                  ),
                                                ),
                                                onPressed: () async {
                                                  final detail =
                                                      await CatalogDbService
                                                          .instance
                                                          .getModelDetail(
                                                              m.slug);
                                                  final v = (detail != null &&
                                                          detail.variants
                                                              .isNotEmpty)
                                                      ? detail.variants.first
                                                      : null;
                                                  final f =
                                                      _detectFuelCategory(
                                                    v?.fuelType ??
                                                        (m.fuelTypes.isNotEmpty
                                                            ? m.fuelTypes.first
                                                            : 'Petrol'),
                                                  );
                                                  final eff =
                                                      _deriveCatalogEfficiency(
                                                    m,
                                                    v,
                                                    f,
                                                  );
                                                  final saved =
                                                      await MyGarageService
                                                          .instance
                                                          .addVehicle(
                                                    GarageVehicle(
                                                      id: '${m.id}_${DateTime.now().millisecondsSinceEpoch}',
                                                      catalogModelId: m.id,
                                                      brand: m.brand,
                                                      modelName: m.modelName,
                                                      variantName:
                                                          v?.variantName,
                                                      vehicleCategory:
                                                          m.vehicleCategory,
                                                      fuelType: f,
                                                      customMileage: eff,
                                                      cardImageUrl:
                                                          m.cardImageUrl,
                                                    ),
                                                  );
                                                  if (ctx.mounted) {
                                                    setSheetState(() =>
                                                        garageVehicles = saved);
                                                  }
                                                  if (mounted) {
                                                    ScaffoldMessenger.of(
                                                            context)
                                                        .showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                          'Saved ${m.displayTitle} to My Garage',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                },
                                              ),
                                              onTap: () async {
                                                final detail =
                                                    await CatalogDbService
                                                        .instance
                                                        .getModelDetail(m.slug);
                                                final variant =
                                                    (detail != null &&
                                                            detail.variants
                                                                .isNotEmpty)
                                                        ? detail.variants.first
                                                        : null;
                                                _applyVehicleSelection(
                                                  m,
                                                  variant,
                                                );
                                                if (sheetCtx.mounted) {
                                                  Navigator.of(sheetCtx).pop();
                                                }
                                              },
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openStatePickerSheet() async {
    String q = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = _states.where((s) {
              if (q.trim().isEmpty) return true;
              final lower = q.toLowerCase();
              return s.stateName.toLowerCase().contains(lower) ||
                  s.stateCode.toLowerCase().contains(lower);
            }).toList();

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.65,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Select State / UT Tariff',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'Search state or UT...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => q = v),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final gpsPt = _lastGpsPoint ?? _startPoint;
                          if (gpsPt != null) {
                            final st = await FuelPriceService.instance
                                .resolveStateFromCoordinates(
                              gpsPt.latitude,
                              gpsPt.longitude,
                            );
                            if (mounted) {
                              setState(() {
                                _userManuallyPickedState = false;
                                _selectedState = st;
                              });
                              _syncPriceControllers();
                            }
                          } else {
                            await _detectCurrentLocation(forceStateUpdate: true);
                          }
                          if (sheetCtx.mounted) {
                            Navigator.of(sheetCtx).pop();
                          }
                        },
                        icon: const Icon(
                          Icons.my_location_rounded,
                          size: 16,
                          color: Color(0xFF0038A8),
                        ),
                        label: const Text(
                          'Use Current GPS State',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0038A8),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF0038A8)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (_, idx) {
                          final st = filtered[idx];
                          final selected =
                              st.stateCode == _selectedState.stateCode;
                          return Container(
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFFF0F5FF)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: selected
                                  ? Border.all(
                                      color: const Color(0xFF0038A8),
                                      width: 1,
                                    )
                                  : null,
                            ),
                            child: ListTile(
                              title: Text(
                                '${st.stateName} (${st.stateCode})',
                                style: TextStyle(
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? const Color(0xFF0038A8)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              subtitle: Text(
                                'P: ₹${st.petrolPrice.toStringAsFixed(2)} • D: ₹${st.dieselPrice.toStringAsFixed(2)} • CNG: ₹${st.cngPrice.toStringAsFixed(2)} • EV: ₹${st.evHomeKwh.toStringAsFixed(2)}/kWh',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: Color(0xFF0038A8),
                                    )
                                  : null,
                              onTap: () {
                                setState(() {
                                  _userManuallyPickedState = true;
                                  _selectedState = st;
                                });
                                _syncPriceControllers();
                                Navigator.of(sheetCtx).pop();
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  double get _totalDistanceKm =>
      _isRoundTrip ? _baseDistanceKm * 2 : _baseDistanceKm;

  double get _totalDurationMinutes =>
      _isRoundTrip ? _baseDurationMinutes * 2 : _baseDurationMinutes;

  double get _effectiveMileage {
    switch (_drivingCondition) {
      case _DrivingCondition.auto:
        return (_baseClaimedMileage * _autoMultiplier).clamp(1.0, 150.0);
      case _DrivingCondition.city:
        return (_baseClaimedMileage * 0.75).clamp(1.0, 150.0);
      case _DrivingCondition.highway:
        return (_baseClaimedMileage * 0.90).clamp(1.0, 150.0);
      case _DrivingCondition.custom:
        return (double.tryParse(_customMileageController.text.trim()) ?? 16.0)
            .clamp(1.0, 150.0);
    }
  }

  double get _effectiveFuelPrice {
    return (double.tryParse(_fuelPriceOverrideController.text.trim()) ??
            _currentFuelUnitPriceFromState())
        .clamp(1.0, 500.0);
  }

  double get _effectiveEvEfficiency {
    return (double.tryParse(_evEfficiencyController.text.trim()) ??
            (_isTwoWheeler ? 30.0 : 6.5))
        .clamp(1.0, 80.0);
  }

  double get _effectiveEvTariff {
    return (double.tryParse(_evTariffOverrideController.text.trim()) ??
            _currentEvTariffFromState())
        .clamp(0.5, 100.0);
  }

  void _addStop() {
    if (_stops.length >= 8) return;
    setState(() {
      _stops.add(null);
      _stopControllers.add(TextEditingController());
      _stopSuggestions.add(const []);
      _searchingStops.add(false);
      _stopSearchAttempted.add(false);
      _stopSearchError.add(false);
      _stopDebounces.add(null);
    });
  }

  void _removeStop(int index) {
    _stopDebounces[index]?.cancel();
    _stopControllers[index].dispose();
    setState(() {
      _stops.removeAt(index);
      _stopControllers.removeAt(index);
      _stopSuggestions.removeAt(index);
      _searchingStops.removeAt(index);
      _stopSearchAttempted.removeAt(index);
      _stopSearchError.removeAt(index);
      _stopDebounces.removeAt(index);
    });
    if (_startPoint != null && _endPoint != null) {
      _fetchOsrmRoute();
    }
  }

  void _moveStop(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _stops.length) return;
    setState(() {
      final s = _stops.removeAt(index);
      _stops.insert(target, s);
      final c = _stopControllers.removeAt(index);
      _stopControllers.insert(target, c);
      final sg = _stopSuggestions.removeAt(index);
      _stopSuggestions.insert(target, sg);
      final sr = _searchingStops.removeAt(index);
      _searchingStops.insert(target, sr);
      final sa = _stopSearchAttempted.removeAt(index);
      _stopSearchAttempted.insert(target, sa);
      final se = _stopSearchError.removeAt(index);
      _stopSearchError.insert(target, se);
      final db = _stopDebounces.removeAt(index);
      _stopDebounces.insert(target, db);
    });
    if (_startPoint != null && _endPoint != null) {
      _fetchOsrmRoute();
    }
  }

  void _onStopQueryChanged(int index, String query) {
    _stopDebounces[index]?.cancel();
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      setState(() {
        _stopSuggestions[index] = const [];
        _searchingStops[index] = false;
        _stopSearchAttempted[index] = false;
        _stopSearchError[index] = false;
      });
      return;
    }
    _stopDebounces[index] = Timer(const Duration(milliseconds: 320), () {
      _searchPhotonForStop(index, trimmed);
    });
  }

  Future<void> _searchPhotonForStop(int index, String query) async {
    if (!mounted || index >= _stops.length) return;
    setState(() {
      _searchingStops[index] = true;
      _stopSearchError[index] = false;
    });
    try {
      final biasLat = (_startPoint?.latitude ?? 12.9716).toStringAsFixed(4);
      final biasLng = (_startPoint?.longitude ?? 77.5946).toStringAsFixed(4);
      final uri = Uri.parse(
        'https://photon.komoot.io/api/?q=${Uri.encodeQueryComponent(query)}&limit=6&lang=en&lat=$biasLat&lon=$biasLng',
      );
      final res = await http
          .get(uri, headers: const {'User-Agent': 'TorqXAuto-TripPlanner/1.0'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final features = (json['features'] as List?) ?? const [];
        final results = features
            .whereType<Map>()
            .map((f) {
              final props = (f['properties'] as Map?) ?? const {};
              final countryCode =
                  props['countrycode']?.toString().toUpperCase();
              if (countryCode != null &&
                  countryCode.isNotEmpty &&
                  countryCode != 'IN') {
                return null;
              }
              final geom = (f['geometry'] as Map?) ?? const {};
              final coords = (geom['coordinates'] as List?) ?? const [];
              if (coords.length < 2) return null;
              final lng = (coords[0] as num?)?.toDouble();
              final lat = (coords[1] as num?)?.toDouble();
              if (lat == null || lng == null) return null;
              final name = (props['name'] ??
                      props['city'] ??
                      props['district'] ??
                      props['state'] ??
                      query)
                  .toString()
                  .trim();
              final subParts = <String>[
                if (props['city'] != null && props['city'].toString() != name)
                  props['city'].toString(),
                if (props['state'] != null) props['state'].toString(),
              ];
              return _PlaceSuggestion(
                name: name,
                subtitle: subParts.join(', '),
                lat: lat,
                lng: lng,
              );
            })
            .whereType<_PlaceSuggestion>()
            .toList();
        if (!mounted || index >= _stops.length) return;
        setState(() {
          _stopSuggestions[index] = results;
          _searchingStops[index] = false;
          _stopSearchAttempted[index] = true;
          _stopSearchError[index] = false;
        });
        return;
      }
      throw Exception('Photon HTTP ${res.statusCode}');
    } catch (_) {
      if (!mounted || index >= _stops.length) return;
      setState(() {
        _stopSuggestions[index] = const [];
        _searchingStops[index] = false;
        _stopSearchAttempted[index] = true;
        _stopSearchError[index] = true;
      });
    }
  }

  Future<void> _openMapPicker({
    required String title,
    LatLng? initialCenter,
    required Future<void> Function(TripLocationPoint picked) onPicked,
  }) async {
    FocusScope.of(context).unfocus();
    final picked = await Navigator.of(context).push<TripLocationPoint>(
      MaterialPageRoute(
        builder: (_) => TripMapPickerScreen(
          isRouteView: false,
          title: title,
          initialCenter: initialCenter ?? _startPoint,
        ),
      ),
    );
    if (picked != null && mounted) {
      await onPicked(picked);
    }
  }

  Future<void> _openFullRouteView() async {
    if (_startPoint == null && _endPoint == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TripMapPickerScreen(
          isRouteView: true,
          title: 'Route Overview',
          startPoint: _startPoint != null
              ? TripLocationPoint(
                  coords: _startPoint!,
                  label: _fromController.text.trim().isNotEmpty
                      ? _fromController.text.trim()
                      : 'Start',
                )
              : null,
          stops: _stops.whereType<TripLocationPoint>().toList(),
          endPoint: _endPoint != null
              ? TripLocationPoint(
                  coords: _endPoint!,
                  label: _toController.text.trim().isNotEmpty
                      ? _toController.text.trim()
                      : 'Destination',
                )
              : null,
          routePoints: _routePoints,
          onOpenGoogleMaps:
              (_startPoint != null && _endPoint != null) ? _launchGoogleMaps : null,
        ),
      ),
    );
  }

  Future<void> _launchGoogleMaps() async {
    final s = _startPoint;
    final e = _endPoint;
    if (s == null || e == null) return;
    final validStops = _stops.whereType<TripLocationPoint>().toList();
    final waypointsParam = validStops.isNotEmpty
        ? '&waypoints=${validStops.map((w) => '${w.coords.latitude},${w.coords.longitude}').join('%7C')}'
        : '';
    final travelMode = _isTwoWheeler ? 'two-wheeler' : 'driving';
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&origin=${s.latitude},${s.longitude}&destination=${e.latitude},${e.longitude}$waypointsParam&travelmode=$travelMode',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _formatDuration(double minutes) {
    final totalMin = minutes.round();
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    if (h <= 0) return '${m}m';
    return '${h}h ${m}m';
  }

  String _formatIndianCurrency(int amount) {
    final s = amount.toString();
    if (s.length <= 3) return '₹$s';
    final last3 = s.substring(s.length - 3);
    final rest = s.substring(0, s.length - 3);
    final buf = StringBuffer();
    for (int i = 0; i < rest.length; i++) {
      if (i > 0 && (rest.length - i) % 2 == 0) {
        buf.write(',');
      }
      buf.write(rest[i]);
    }
    return '₹$buf,$last3';
  }

  @override
  Widget build(BuildContext context) {
    final isEv = _fuelType == 'Electric';
    final distKm = _totalDistanceKm;
    final energyOrFuelNeeded = isEv
        ? (distKm / _effectiveEvEfficiency) *
            (_includeChargingLoss ? 1.10 : 1.0)
        : (distKm / _effectiveMileage) *
            (_includeFuelBuffer ? 1.10 : 1.0);
    final tripCost = isEv
        ? energyOrFuelNeeded * _effectiveEvTariff
        : energyOrFuelNeeded * _effectiveFuelPrice;
    final costPerKm = distKm > 0 ? tripCost / distKm : 0.0;
    final costPerPerson = tripCost / _passengers;

    final unitLabel =
        isEv ? 'kWh' : (_fuelType == 'CNG' ? 'kg' : 'L');

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: const TorqXBrandHeader(
        title: 'Trip Planner',
        showBackButton: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // Interactive Route Map
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 230,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter:
                          _startPoint ?? const LatLng(12.9716, 77.5946),
                      initialZoom: 11,
                      onTap: (_, _) => _openFullRouteView(),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.torqx.consumer',
                      ),
                      if (_routePoints.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _routePoints,
                              strokeWidth: 4.5,
                              color: const Color(0xFF0038A8),
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          if (_startPoint != null)
                            Marker(
                              point: _startPoint!,
                              width: 22,
                              height: 22,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF059669),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 3,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black26,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ...() {
                            final validStops =
                                _stops.whereType<TripLocationPoint>().toList();
                            return [
                              for (int i = 0; i < validStops.length; i++)
                                Marker(
                                  point: validStops[i].coords,
                                  width: 24,
                                  height: 24,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF59E0B),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Colors.black26,
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '${i + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                            ];
                          }(),
                          if (_endPoint != null)
                            Marker(
                              point: _endPoint!,
                              width: 34,
                              height: 34,
                              child: const Icon(
                                Icons.location_pin,
                                color: Color(0xFF0038A8),
                                size: 34,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (_startPoint != null || _endPoint != null)
                    Positioned(
                      bottom: 10,
                      right: 10,
                      child: InkWell(
                        onTap: _openFullRouteView,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: const [
                              BoxShadow(color: Colors.black12, blurRadius: 4),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.open_in_full_rounded,
                                size: 13,
                                color: Color(0xFF0038A8),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Expand Map',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0038A8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (_loadingGps || _loadingRoute)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _loadingRoute
                                  ? 'Fetching route...'
                                  : 'Locating...',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_routeError != null) ...[
            const SizedBox(height: 6),
            Text(
              _routeError!,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFFB45309),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 12),

          // From / To Inputs & Trip Mode
          Container(
            key: _routeCardKey,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _fromController,
                  focusNode: _fromFocusNode,
                  onChanged: (v) => _onSearchQueryChanged(v, isFrom: true),
                  decoration: InputDecoration(
                    labelText: 'From',
                    hintText: 'Starting city or address',
                    prefixIcon: const Icon(
                      Icons.circle,
                      size: 12,
                      color: Color(0xFF059669),
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_startPoint != null &&
                            _fromController.text.trim().isNotEmpty)
                          IconButton(
                            tooltip: 'Save to My Places',
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              _findFavouriteForCoords(
                                        _startPoint!.latitude,
                                        _startPoint!.longitude,
                                      ) !=
                                      null
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: _findFavouriteForCoords(
                                        _startPoint!.latitude,
                                        _startPoint!.longitude,
                                      ) !=
                                      null
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF64748B),
                              size: 20,
                            ),
                            onPressed: () => _openSaveFavouriteSheet(
                              address: _fromController.text.trim(),
                              lat: _startPoint!.latitude,
                              lng: _startPoint!.longitude,
                            ),
                          ),
                        IconButton(
                          tooltip: 'Pick on Map',
                          icon: const Icon(
                            Icons.add_location_alt_outlined,
                            color: Color(0xFF0038A8),
                            size: 20,
                          ),
                          onPressed: () => _openMapPicker(
                            title: 'Pick Origin',
                            initialCenter: _startPoint,
                            onPicked: (picked) async {
                              setState(() {
                                _startPoint = picked.coords;
                                _fromController.text = picked.label;
                                _fromSuggestions = const [];
                                _fromSearchAttempted = false;
                                _fromSearchError = false;
                              });
                              final state = await FuelPriceService.instance
                                  .resolveStateFromCoordinates(
                                picked.coords.latitude,
                                picked.coords.longitude,
                              );
                              if (mounted) {
                                setState(() => _selectedState = state);
                                _syncPriceControllers();
                              }
                              await _saveRecentPlace(
                                label: picked.label,
                                lat: picked.coords.latitude,
                                lng: picked.coords.longitude,
                                state: state.stateName,
                              );
                              if (_endPoint != null) {
                                await _fetchOsrmRoute();
                              }
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: 'Use My Current Location',
                          icon: const Icon(
                            Icons.my_location_rounded,
                            color: Color(0xFF0038A8),
                            size: 20,
                          ),
                          onPressed: _detectCurrentLocation,
                        ),
                      ],
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                if (_searchingFrom)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_fromSuggestions.isNotEmpty ||
                    _fromSearchAttempted ||
                    _fromSearchError)
                  _buildSuggestionsList(
                    _fromSuggestions,
                    isFrom: true,
                    hasError: _fromSearchError,
                    query: _fromController.text.trim(),
                  )
                else if (_fromFocusNode.hasFocus &&
                    _fromController.text.trim().length < 2 &&
                    (_favouritePlaces.isNotEmpty || _recentPlaces.isNotEmpty))
                  _buildRecentPlacesDropdown(isFrom: true),
                for (int i = 0; i < _stops.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 19),
                    child: Container(
                      width: 2,
                      height: 10,
                      color: const Color(0xFFCBD5E1),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _stopControllers[i],
                          onChanged: (v) => _onStopQueryChanged(i, v),
                          decoration: InputDecoration(
                            labelText: 'Stop ${i + 1}',
                            hintText: 'Add intermediate stop',
                            prefixIcon: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF59E0B),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Pick Stop on Map',
                                  icon: const Icon(
                                    Icons.add_location_alt_outlined,
                                    color: Color(0xFF0038A8),
                                    size: 19,
                                  ),
                                  onPressed: () => _openMapPicker(
                                    title: 'Pick Stop ${i + 1}',
                                    initialCenter:
                                        _stops[i]?.coords ?? _startPoint,
                                    onPicked: (picked) async {
                                      setState(() {
                                        _stops[i] = picked;
                                        _stopControllers[i].text = picked.label;
                                        _stopSuggestions[i] = const [];
                                        _stopSearchAttempted[i] = false;
                                        _stopSearchError[i] = false;
                                      });
                                      if (_startPoint != null &&
                                          _endPoint != null) {
                                        await _fetchOsrmRoute();
                                      }
                                    },
                                  ),
                                ),
                                if (i > 0)
                                  IconButton(
                                    tooltip: 'Move Up',
                                    icon: const Icon(
                                      Icons.arrow_upward_rounded,
                                      size: 17,
                                    ),
                                    onPressed: () => _moveStop(i, -1),
                                  ),
                                if (i < _stops.length - 1)
                                  IconButton(
                                    tooltip: 'Move Down',
                                    icon: const Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 17,
                                    ),
                                    onPressed: () => _moveStop(i, 1),
                                  ),
                                IconButton(
                                  tooltip: 'Remove Stop',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: Color(0xFFDC2626),
                                  ),
                                  onPressed: () => _removeStop(i),
                                ),
                              ],
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_searchingStops[i])
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (_stopSuggestions[i].isNotEmpty ||
                      _stopSearchAttempted[i] ||
                      _stopSearchError[i])
                    _buildStopSuggestionsList(i),
                ],
                Padding(
                  padding: const EdgeInsets.only(left: 19),
                  child: Container(
                    width: 2,
                    height: 10,
                    color: const Color(0xFFCBD5E1),
                  ),
                ),
                TextField(
                  controller: _toController,
                  focusNode: _toFocusNode,
                  onChanged: (v) => _onSearchQueryChanged(v, isFrom: false),
                  decoration: InputDecoration(
                    labelText: 'To (Destination)',
                    hintText: 'Search destination in India (e.g. Hoskote)',
                    prefixIcon: const Icon(
                      Icons.location_on_rounded,
                      size: 18,
                      color: Color(0xFF0038A8),
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_endPoint != null &&
                            _toController.text.trim().isNotEmpty)
                          IconButton(
                            tooltip: 'Save to My Places',
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              _findFavouriteForCoords(
                                        _endPoint!.latitude,
                                        _endPoint!.longitude,
                                      ) !=
                                      null
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: _findFavouriteForCoords(
                                        _endPoint!.latitude,
                                        _endPoint!.longitude,
                                      ) !=
                                      null
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF64748B),
                              size: 20,
                            ),
                            onPressed: () => _openSaveFavouriteSheet(
                              address: _toController.text.trim(),
                              lat: _endPoint!.latitude,
                              lng: _endPoint!.longitude,
                            ),
                          ),
                        IconButton(
                          tooltip: 'Pick on Map',
                          icon: const Icon(
                            Icons.add_location_alt_outlined,
                            color: Color(0xFF0038A8),
                            size: 20,
                          ),
                          onPressed: () => _openMapPicker(
                            title: 'Pick Destination',
                            initialCenter: _endPoint ?? _startPoint,
                            onPicked: (picked) async {
                              setState(() {
                                _endPoint = picked.coords;
                                _toController.text = picked.label;
                                _toSuggestions = const [];
                                _toSearchAttempted = false;
                                _toSearchError = false;
                                _isCostRevealed = false;
                              });
                              await _saveRecentPlace(
                                label: picked.label,
                                lat: picked.coords.latitude,
                                lng: picked.coords.longitude,
                              );
                              if (_startPoint != null) {
                                await _fetchOsrmRoute();
                              }
                            },
                          ),
                        ),
                        if (_toController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              setState(() {
                                _toController.clear();
                                _endPoint = null;
                                _toSuggestions = const [];
                                _toSearchAttempted = false;
                                _toSearchError = false;
                                _routePoints = const [];
                                _baseDistanceKm = 0;
                                _baseDurationMinutes = 0;
                                _isCostRevealed = false;
                              });
                            },
                          ),
                      ],
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                if (_searchingTo)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_toSuggestions.isNotEmpty ||
                    _toSearchAttempted ||
                    _toSearchError)
                  _buildSuggestionsList(
                    _toSuggestions,
                    isFrom: false,
                    hasError: _toSearchError,
                    query: _toController.text.trim(),
                  )
                else if (_toFocusNode.hasFocus &&
                    _toController.text.trim().length < 2 &&
                    (_favouritePlaces.isNotEmpty || _recentPlaces.isNotEmpty))
                  _buildRecentPlacesDropdown(isFrom: false),
                if (_stops.length < 8) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _addStop,
                      icon: const Icon(
                        Icons.add_location_alt_outlined,
                        size: 17,
                        color: Color(0xFF0038A8),
                      ),
                      label: const Text(
                        '+ Add Stop',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0038A8),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _buildModeChip(
                        label: 'One-Way',
                        selected: !_isRoundTrip,
                        onTap: () => setState(() => _isRoundTrip = false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildModeChip(
                        label: 'Round Trip (2x)',
                        selected: _isRoundTrip,
                        onTap: () => setState(() => _isRoundTrip = true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _buildQuickPlacesRow(),
          const SizedBox(height: 12),

          // Vehicle Picker & Efficiency Section
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Vehicle & Efficiency',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openVehiclePickerSheet,
                      icon: const Icon(Icons.directions_car_rounded, size: 17),
                      label: Text(
                        _selectedModel == null ? 'Pick Vehicle' : 'Change',
                      ),
                    ),
                  ],
                ),
                if (_selectedGarageVehicle != null || _selectedModel != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        _buildSelectedVehicleThumbnail(),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _selectedGarageVehicle != null
                                ? '${_selectedGarageVehicle!.displayTitle}${_selectedGarageVehicle!.variantName != null ? ' • ${_selectedGarageVehicle!.variantName}' : ''}'
                                : '${_selectedModel!.displayTitle}${_selectedVariant != null ? ' • ${_selectedVariant!.variantName}' : ''}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0038A8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0;
                          i <
                              ['Petrol', 'Diesel', 'CNG', 'Hybrid', 'Electric']
                                  .length;
                          i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Builder(
                          builder: (_) {
                            final f = [
                              'Petrol',
                              'Diesel',
                              'CNG',
                              'Hybrid',
                              'Electric',
                            ][i];
                            final active = _fuelType == f;
                            return ChoiceChip(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              labelPadding: EdgeInsets.zero,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                f,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: active,
                              selectedColor: const Color(0xFFEFF6FF),
                              labelStyle: TextStyle(
                                color: active
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFF475569),
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                              onSelected: (_) {
                                final baseline = CatalogEfficiencyResolver
                                    .smartBaselineEfficiency(
                                  vehicleCategory:
                                      _isTwoWheeler ? 'bike' : 'car',
                                  fuelType: f,
                                  modelName: _selectedGarageVehicle
                                          ?.displayTitle ??
                                      _selectedModel?.displayTitle,
                                );
                                setState(() {
                                  _fuelType = f;
                                  _hasConfirmedCustomEfficiency = true;
                                  if (_selectedGarageVehicle == null &&
                                      _selectedModel == null) {
                                    _baseClaimedMileage = baseline;
                                    _customMileageController.text =
                                        baseline.toStringAsFixed(1);
                                    _evEfficiencyController.text =
                                        baseline.toStringAsFixed(1);
                                  }
                                });
                                _syncPriceControllers();
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (!isEv) ...[
                  const Text(
                    'Driving Condition',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _buildModeChip(
                          label: 'Auto',
                          selected: _drivingCondition == _DrivingCondition.auto,
                          onTap: () => setState(
                            () => _drivingCondition = _DrivingCondition.auto,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildModeChip(
                          label: 'City',
                          selected: _drivingCondition == _DrivingCondition.city,
                          onTap: () => setState(
                            () => _drivingCondition = _DrivingCondition.city,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildModeChip(
                          label: 'Highway',
                          selected:
                              _drivingCondition == _DrivingCondition.highway,
                          onTap: () => setState(
                            () => _drivingCondition = _DrivingCondition.highway,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildModeChip(
                          label: 'Custom',
                          selected:
                              _drivingCondition == _DrivingCondition.custom,
                          onTap: () => setState(
                            () => _drivingCondition = _DrivingCondition.custom,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_drivingCondition == _DrivingCondition.custom)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(
                        controller: _customMileageController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(
                          () => _hasConfirmedCustomEfficiency = true,
                        ),
                        decoration: InputDecoration(
                          labelText:
                              'Custom Mileage (km/${_fuelType == 'CNG' ? 'kg' : 'L'})',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _drivingCondition == _DrivingCondition.auto
                            ? 'Auto-detected: $_autoConditionLabel (${_effectiveMileage.toStringAsFixed(1)} km/$unitLabel)'
                            : 'Effective Mileage: ${_effectiveMileage.toStringAsFixed(1)} km/$unitLabel (claimed ${_baseClaimedMileage.toStringAsFixed(1)})',
                        style: TextStyle(
                          fontSize: 12,
                          color: _drivingCondition == _DrivingCondition.auto
                              ? const Color(0xFF64748B)
                              : const Color(0xFF475569),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: InkWell(
                          onTap: _openStatePickerSheet,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${_selectedState.stateName} • ₹${_currentFuelUnitPriceFromState().toStringAsFixed(2)}/$unitLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0038A8),
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_drop_down_rounded,
                                  color: Color(0xFF0038A8),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _fuelPriceOverrideController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(
                          () => _hasConfirmedCustomEfficiency = true,
                        ),
                          decoration: InputDecoration(
                            labelText: '₹/$unitLabel',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  const Text(
                    'EV Charging Type',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _buildModeChip(
                          label: 'Home',
                          selected: _evChargingType == _EvChargingType.home,
                          onTap: () {
                            setState(
                              () => _evChargingType = _EvChargingType.home,
                            );
                            _syncPriceControllers();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildModeChip(
                          label: 'Public AC',
                          selected: _evChargingType == _EvChargingType.publicAc,
                          onTap: () {
                            setState(
                              () => _evChargingType = _EvChargingType.publicAc,
                            );
                            _syncPriceControllers();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildModeChip(
                          label: 'Public DC Fast',
                          selected: _evChargingType == _EvChargingType.publicDc,
                          onTap: () {
                            setState(
                              () => _evChargingType = _EvChargingType.publicDc,
                            );
                            _syncPriceControllers();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _evEfficiencyController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(
                          () => _hasConfirmedCustomEfficiency = true,
                        ),
                          decoration: InputDecoration(
                            labelText: 'Efficiency (km/kWh)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _evTariffOverrideController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(
                          () => _hasConfirmedCustomEfficiency = true,
                        ),
                          decoration: InputDecoration(
                            labelText: 'Tariff (₹/kWh)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: _openStatePickerSheet,
                      child: Text(
                        'State: ${_selectedState.stateName} ▾',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0038A8),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          isEv
                              ? '+10% charging loss'
                              : '+10% AC & traffic buffer',
                          style: const TextStyle(fontSize: 12),
                        ),
                        Switch(
                          value:
                              isEv ? _includeChargingLoss : _includeFuelBuffer,
                          activeThumbColor: const Color(0xFF059669),
                          onChanged: (v) => setState(() {
                            if (isEv) {
                              _includeChargingLoss = v;
                            } else {
                              _includeFuelBuffer = v;
                            }
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (_endPoint != null && _baseDistanceKm > 0) ...[
            if (_hasVehicleSelected && !_isCostRevealed) ...[
              _buildPreRevealAdSlot(),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: _revealTripCost,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0038A8),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Show Estimated Trip Cost',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ] else
              // Trip Summary Card
              Container(
                key: _costCardKey,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                if (_hasVehicleSelected) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Estimated Trip Cost',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatIndianCurrency(tripCost.round()),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0038A8),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '₹${costPerKm.toStringAsFixed(2)}/km',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _buildSummaryMetric(
                        'Road Distance',
                        '${distKm.toStringAsFixed(0)} km',
                      ),
                      _buildSummaryMetric(
                        'Est. Drive Time',
                        _formatDuration(_totalDurationMinutes),
                      ),
                      _buildSummaryMetric(
                        isEv ? 'Energy Needed' : 'Fuel Needed',
                        '${energyOrFuelNeeded.toStringAsFixed(1)} $unitLabel',
                      ),
                    ],
                  ),
                  const Divider(height: 22, color: Color(0xFFF1F5F9)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Split by Passengers',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: _passengers > 1
                                ? () => setState(() => _passengers--)
                                : null,
                          ),
                          Text(
                            '$_passengers',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: _passengers < 8
                                ? () => setState(() => _passengers++)
                                : null,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_formatIndianCurrency(costPerPerson.round())} / person',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ] else ...[
                  if (_startPoint != null && _endPoint != null) ...[
                    Row(
                      children: [
                        _buildSummaryMetric(
                          'Road Distance',
                          '${distKm.toStringAsFixed(0)} km',
                        ),
                        _buildSummaryMetric(
                          'Est. Drive Time',
                          _formatDuration(_totalDurationMinutes),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Select a vehicle to calculate estimated fuel / EV cost',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton.icon(
                          onPressed: _openVehiclePickerSheet,
                          icon: const Icon(
                            Icons.directions_car_rounded,
                            size: 18,
                          ),
                          label: const Text(
                            'Pick Vehicle',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0038A8),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_hasVehicleSelected) ...[
                  const SizedBox(height: 12),
                  _buildCompactCostCardAdSlot(),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: (_startPoint != null && _endPoint != null)
                        ? _launchGoogleMaps
                        : null,
                    icon: const Icon(Icons.navigation_rounded),
                    label: Text(
                      _endPoint == null
                          ? 'Select Destination to Navigate'
                          : 'Navigate in Google Maps',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0038A8),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedVehicleThumbnail() {
    final rawUrl = (_selectedGarageVehicle?.cardImageUrl ??
            _selectedModel?.cardImageUrl ??
            '')
        .trim();
    final imageUrl =
        MyGarageService.isInvalidLogoImageUrl(rawUrl) ? '' : rawUrl;

    Widget fallback() {
      return Container(
        width: 48,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFFE0E7FF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          _isTwoWheeler
              ? Icons.two_wheeler_rounded
              : Icons.directions_car_rounded,
          size: 18,
          color: const Color(0xFF0038A8),
        ),
      );
    }

    if (imageUrl.isEmpty) {
      return fallback();
    }

    return Container(
      width: 48,
      height: 34,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        width: 48,
        height: 34,
        fit: BoxFit.contain,
        placeholder: (_, _) => fallback(),
        errorWidget: (_, _, _) => fallback(),
      ),
    );
  }

  /// Compact labeled ad slot rendered directly above `Show Estimated Trip Cost`,
  /// ready to swap in `GET /api/ads/active?placement=trip_cost_pre_reveal`.
  Widget _buildPreRevealAdSlot() {
    return Container(
      height: 68,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'Ad',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                  height: 1.1,
                ),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(left: 26, right: 2),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0E7FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.local_gas_station_rounded,
                      color: Color(0xFF0038A8),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Fuel Cashback & FASTag Deals',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Save on highway fuel stops & tolls',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Compact labeled ad slot inside the revealed Estimated Trip Cost card,
  /// ready to swap in `GET /api/ads/active?placement=trip_cost_card`.
  Widget _buildCompactCostCardAdSlot() {
    return Container(
      height: 56,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'Ad',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                  height: 1.1,
                ),
              ),
            ),
          ),
          const Center(
            child: Padding(
              padding: EdgeInsets.only(left: 28, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Save on Fuel, FASTag & Road Trip Insurance',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          'Partner fuel cards & roadside assistance',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _revealTripCost() async {
    BuildContext? dialogContext;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Calculating Trip Cost',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) {
        dialogContext = ctx;
        return const PopScope(
          canPop: false,
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: _TripCostLoaderDialog(),
            ),
          ),
        );
      },
    );

    await Future<void>.delayed(const Duration(seconds: 2));

    if (!mounted) return;
    if (dialogContext != null && dialogContext!.mounted) {
      Navigator.of(dialogContext!).pop();
    }

    setState(() {
      _isCostRevealed = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _costCardKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: 0.5,
        );
      }
    });
  }

  Widget _buildStopSuggestionsList(int index) {
    final items = _stopSuggestions[index];
    final hasError = _stopSearchError[index];
    final query = _stopControllers[index].text.trim();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: hasError
          ? ListTile(
              dense: true,
              leading: const Icon(
                Icons.wifi_off_rounded,
                size: 18,
                color: Color(0xFFDC2626),
              ),
              title: const Text(
                'Unable to search places. Tap to retry.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFFDC2626)),
              ),
              onTap: () => _searchPhotonForStop(index, query),
            )
          : items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Text(
                    'No matching places found',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                )
              : Column(
                  children: items
                      .map(
                        (p) => ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: Color(0xFF0038A8),
                          ),
                          title: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                          subtitle: p.subtitle.isNotEmpty
                              ? Text(
                                  p.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                )
                              : null,
                          onTap: () async {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              _stops[index] = TripLocationPoint(
                                coords: LatLng(p.lat, p.lng),
                                label: p.shortLabel,
                              );
                              _stopControllers[index].text = p.shortLabel;
                              _stopSuggestions[index] = const [];
                              _stopSearchAttempted[index] = false;
                              _stopSearchError[index] = false;
                            });
                            if (_startPoint != null && _endPoint != null) {
                              await _fetchOsrmRoute();
                            }
                          },
                        ),
                      )
                      .toList(),
                ),
    );
  }

  Widget _buildQuickPlacesRow() {
    _FavouritePlace? homePlace;
    _FavouritePlace? workPlace;
    final customPlaces = <_FavouritePlace>[];
    for (final p in _favouritePlaces) {
      if (p.icon == 'home' && homePlace == null) {
        homePlace = p;
      } else if (p.icon == 'work' && workPlace == null) {
        workPlace = p;
      } else {
        customPlaces.add(p);
      }
    }

    Widget buildChip({
      required String label,
      required VoidCallback onTap,
      bool isSaved = false,
      bool isAdd = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ActionChip(
          onPressed: onTap,
          backgroundColor: isAdd
              ? const Color(0xFFF1F5F9)
              : (isSaved ? const Color(0xFFEFF6FF) : Colors.white),
          side: BorderSide(
            color: isSaved
                ? const Color(0xFFBFDBFE)
                : const Color(0xFFE2E8F0),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          label: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isAdd
                  ? const Color(0xFF0038A8)
                  : (isSaved
                      ? const Color(0xFF0038A8)
                      : const Color(0xFF334155)),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 38,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            buildChip(
              label: '🏠 Home',
              isSaved: homePlace != null,
              onTap: () {
                if (homePlace != null) {
                  _selectFavouritePlace(homePlace);
                } else {
                  _openAddOrSetPlaceSheet(
                    presetLabel: 'Home',
                    presetIcon: 'home',
                  );
                }
              },
            ),
            buildChip(
              label: '🏢 Work',
              isSaved: workPlace != null,
              onTap: () {
                if (workPlace != null) {
                  _selectFavouritePlace(workPlace);
                } else {
                  _openAddOrSetPlaceSheet(
                    presetLabel: 'Work',
                    presetIcon: 'work',
                  );
                }
              },
            ),
            for (final p in customPlaces)
              buildChip(
                label: '⭐ ${p.label}',
                isSaved: true,
                onTap: () => _selectFavouritePlace(p),
              ),
            buildChip(
              label: '+ Add Place',
              isAdd: true,
              onTap: () => _openAddOrSetPlaceSheet(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentPlacesDropdown({required bool isFrom}) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_favouritePlaces.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'My Places',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0038A8),
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            for (final fav in _favouritePlaces)
              ListTile(
                dense: true,
                leading: Icon(
                  fav.icon == 'home'
                      ? Icons.home_rounded
                      : (fav.icon == 'work'
                          ? Icons.work_rounded
                          : Icons.star_rounded),
                  size: 18,
                  color: fav.icon == 'star'
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF0038A8),
                ),
                title: Text(
                  fav.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
                subtitle: fav.address.isNotEmpty && fav.address != fav.label
                    ? Text(
                        fav.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      )
                    : null,
                trailing: IconButton(
                  tooltip: 'Delete saved place',
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Color(0xFF94A3B8),
                  ),
                  onPressed: () => _removeFavouritePlace(fav.id),
                ),
                onTap: () => _selectFavouritePlace(fav, isFromOverride: isFrom),
              ),
            if (_recentPlaces.isNotEmpty)
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
          ],
          if (_recentPlaces.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Recent Searches',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearRecentPlaces,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Clear',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0038A8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            for (int i = 0; i < _recentPlaces.length; i++)
              ListTile(
                dense: true,
                leading: const Icon(
                  Icons.history_rounded,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
                title: Text(
                  _recentPlaces[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
                subtitle: (_recentPlaces[i].subtitle.isNotEmpty ||
                        _recentPlaces[i].state.isNotEmpty)
                    ? Text(
                        _recentPlaces[i].subtitle.isNotEmpty
                            ? _recentPlaces[i].subtitle
                            : _recentPlaces[i].state,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      )
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Save to My Places',
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        _findFavouriteForCoords(
                                  _recentPlaces[i].lat,
                                  _recentPlaces[i].lng,
                                ) !=
                                null
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: 18,
                        color: _findFavouriteForCoords(
                                  _recentPlaces[i].lat,
                                  _recentPlaces[i].lng,
                                ) !=
                                null
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF94A3B8),
                      ),
                      onPressed: () => _openSaveFavouriteSheet(
                        address: _recentPlaces[i].label,
                        lat: _recentPlaces[i].lat,
                        lng: _recentPlaces[i].lng,
                        state: _recentPlaces[i].state,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove',
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Color(0xFF94A3B8),
                      ),
                      onPressed: () => _removeRecentPlace(i),
                    ),
                  ],
                ),
                onTap: () =>
                    _selectRecentPlace(_recentPlaces[i], isFrom: isFrom),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSuggestionsList(
    List<_PlaceSuggestion> items, {
    required bool isFrom,
    required bool hasError,
    required String query,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: hasError
          ? ListTile(
              dense: true,
              leading: const Icon(
                Icons.wifi_off_rounded,
                size: 18,
                color: Color(0xFFDC2626),
              ),
              title: const Text(
                'Unable to search places. Tap to retry.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFFDC2626)),
              ),
              onTap: () => _searchPhoton(query, isFrom: isFrom),
            )
          : items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Text(
                    'No matching places found',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                )
              : Column(
                  children: items
                      .map(
                        (p) => ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: Color(0xFF0038A8),
                          ),
                          title: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                          subtitle: p.subtitle.isNotEmpty
                              ? Text(
                                  p.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                )
                              : null,
                          onTap: () => _selectPlace(p, isFrom: isFrom),
                        ),
                      )
                      .toList(),
                ),
    );
  }

  Widget _buildModeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                selected ? const Color(0xFF0038A8) : const Color(0xFFE2E8F0),
            width: selected ? 1.2 : 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color:
                selected ? const Color(0xFF0038A8) : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryMetric(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }
}

class _TripCostLoaderDialog extends StatelessWidget {
  const _TripCostLoaderDialog();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Calculating Trip Cost...',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 14),
            // Square / medium-rectangle Sponsored Ad card ready for GET /api/ads/active?placement=trip_cost_loader
            Container(
              width: double.infinity,
              height: 220,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFE2E8F0),
                  width: 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          'Ad',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Sponsored',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0E7FF),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.local_gas_station_rounded,
                              color: Color(0xFF0038A8),
                              size: 34,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'TorqX Partner Fuel & FASTag Offers',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Earn cashback on highway fuel stops,\nFASTag recharges & roadside assistance',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const TorqxMuscleCarLoader(
              height: 56,
              message: 'Calculating route fuel cost...',
            ),
          ],
        ),
      ),
    );
  }
}
