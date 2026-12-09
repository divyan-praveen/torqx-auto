import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../services/ev_charging_service.dart';
import '../services/garage_finder_service.dart';
import '../services/route_service.dart';
import '../widgets/ev_socket_icon.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_split_pin_map.dart';

class EvChargingScreen extends StatefulWidget {
  const EvChargingScreen({super.key});

  @override
  State<EvChargingScreen> createState() => _EvChargingScreenState();
}

class _EvChargingScreenState extends State<EvChargingScreen>
    with WidgetsBindingObserver {
  static const List<String> _filters = [
    'All',
    'Fast DC',
    'AC / Slow',
    '2W',
  ];

  static const List<String> _networks = [
    'All Networks',
    'Statiq',
    'Ather Grid',
    'Tata Power',
    'Zeon',
    'Shell',
  ];

  EvChargingResult? _result;
  bool _loading = true;
  String _selectedFilter = 'All';
  String _selectedNetwork = 'All Networks';
  _IndiaEvCity? _selectedCity;
  String? _expandedStationKey;
  String? _selectedStationKey;
  String? _pinnedTopStationId;
  String? _loadingStationKey;
  final MapController _mapController = MapController();
  final ScrollController _listScrollController = ScrollController();
  final Map<String, GlobalKey> _cardKeys = {};
  final Map<String, EvStationDetail> _stationDetailsCache = {};
  final Map<String, String> _stationDetailErrors = {};
  final Map<String, String> _stationLiveStatus = {};
  List<LatLng> _activeRoutePoints = const [];

  static const List<_IndiaEvCity> _panIndiaCities = [
    _IndiaEvCity('Bengaluru', 'Karnataka', 12.9716, 77.5946),
    _IndiaEvCity('Mumbai', 'Maharashtra', 19.0760, 72.8777),
    _IndiaEvCity('Delhi NCR', 'Delhi', 28.6139, 77.2090),
    _IndiaEvCity('Chennai', 'Tamil Nadu', 13.0827, 80.2707),
    _IndiaEvCity('Hyderabad', 'Telangana', 17.3850, 78.4867),
    _IndiaEvCity('Pune', 'Maharashtra', 18.5204, 73.8567),
    _IndiaEvCity('Kochi', 'Kerala', 9.9312, 76.2673),
    _IndiaEvCity('Ahmedabad', 'Gujarat', 23.0225, 72.5714),
    _IndiaEvCity('Jaipur', 'Rajasthan', 26.9124, 75.7873),
    _IndiaEvCity('Kolkata', 'West Bengal', 22.5726, 88.3639),
    _IndiaEvCity('Gurugram', 'Haryana', 28.4595, 77.0266),
    _IndiaEvCity('Noida', 'Uttar Pradesh', 28.5355, 77.3910),
    _IndiaEvCity('Chandigarh', 'Chandigarh', 30.7333, 76.7794),
    _IndiaEvCity('Surat', 'Gujarat', 21.1702, 72.8311),
    _IndiaEvCity('Vadodara', 'Gujarat', 22.3072, 73.1812),
    _IndiaEvCity('Indore', 'Madhya Pradesh', 22.7196, 75.8577),
    _IndiaEvCity('Bhopal', 'Madhya Pradesh', 23.2599, 77.4126),
    _IndiaEvCity('Lucknow', 'Uttar Pradesh', 26.8467, 80.9462),
    _IndiaEvCity('Coimbatore', 'Tamil Nadu', 11.0168, 76.9558),
    _IndiaEvCity('Visakhapatnam', 'Andhra Pradesh', 17.6868, 83.2185),
    _IndiaEvCity('Nagpur', 'Maharashtra', 21.1458, 79.0882),
    _IndiaEvCity('Mysuru', 'Karnataka', 12.2958, 76.6394),
    _IndiaEvCity('Mangaluru', 'Karnataka', 12.9141, 74.8560),
    _IndiaEvCity('Panaji', 'Goa', 15.4909, 73.8278),
    _IndiaEvCity('Bhubaneswar', 'Odisha', 20.2961, 85.8245),
    _IndiaEvCity('Thiruvananthapuram', 'Kerala', 8.5241, 76.9366),
    _IndiaEvCity('Guwahati', 'Assam', 26.1445, 91.7362),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedCity = null;
    _loadStations();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mapController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _selectedCity == null &&
        _result?.locationStatus != GarageLocationStatus.ready) {
      _loadStations();
    }
  }

  Future<void> _loadStations() async {
    setState(() {
      _loading = true;
      _activeRoutePoints = const [];
      _selectedStationKey = null;
      _pinnedTopStationId = null;
    });
    final city = _selectedCity;
    final res = await EvChargingService.instance.findNearbyStations(
      customLat: city?.lat,
      customLng: city?.lng,
      customLabel: city?.name,
    );
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
    if (res.stations.isNotEmpty) {
      _prefetchTopStationStatuses(res.stations);
    }
  }

  String _deriveStationStatus(EvStationDetail detail) {
    final connectors = detail.chargers.expand((c) => c.connectors).toList();
    if (connectors.isEmpty) return 'available';
    if (connectors.any((c) {
      final st = c.status.toLowerCase();
      return c.availability ||
          (st.contains('available') && !st.contains('unavailable'));
    })) {
      return 'available';
    }
    if (connectors.any((c) => c.status.toLowerCase().contains('charging'))) {
      return 'charging';
    }
    if (connectors.any((c) {
      final st = c.status.toLowerCase();
      return st.contains('fault') || st.contains('unavailable');
    })) {
      return 'faulted';
    }
    return 'available';
  }

  Future<void> _prefetchTopStationStatuses(
    List<EvChargingStation> stations,
  ) async {
    final targets = stations
        .where(
          (s) =>
              s.numericId != null &&
              s.numericId! > 0 &&
              !_stationLiveStatus.containsKey(s.id),
        )
        .take(8)
        .toList();
    if (targets.isEmpty) return;

    await Future.wait(
      targets.map((s) async {
        try {
          final detail = await EvChargingService.instance
              .fetchStationDetails(s.numericId!);
          if (!mounted) return;
          final key = _stationKey(s);
          final status = _deriveStationStatus(detail);
          setState(() {
            _stationDetailsCache[key] = detail;
            _stationLiveStatus[s.id] = status;
          });
        } catch (_) {}
      }),
    );
  }

  Future<void> _loadRouteToStation(EvChargingStation station) async {
    final userLat = _result?.userLat;
    final userLng = _result?.userLng;
    if (userLat == null ||
        userLng == null ||
        station.latitude == 0 ||
        station.longitude == 0) {
      return;
    }
    final targetKey = _stationKey(station);
    final pts = await RouteService.instance.fetchDrivingRoute(
      userLat,
      userLng,
      station.latitude,
      station.longitude,
    );
    if (!mounted || _selectedStationKey != targetKey) return;
    setState(() => _activeRoutePoints = pts);
  }

  Future<void> _showCityPickerSheet() async {
    final selection =
        await showModalBottomSheet<({bool useGps, _IndiaEvCity? city})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _IndiaCityPickerSheet(
        cities: _panIndiaCities,
        selectedCity: _selectedCity,
      ),
    );
    if (!mounted || selection == null) return;
    if (selection.useGps) {
      if (_selectedCity != null) {
        setState(() => _selectedCity = null);
        _loadStations();
      }
    } else if (selection.city != null) {
      setState(() => _selectedCity = selection.city);
      _loadStations();
    }
  }

  Future<void> _showNetworkPickerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1D5DB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Select Charging Network',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ),
                    if (_selectedNetwork != 'All Networks')
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _selectedNetwork = 'All Networks';
                            _pinnedTopStationId = null;
                          });
                          Navigator.pop(sheetCtx);
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF0038A8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                ..._networks.map((net) {
                  final selected = _selectedNetwork == net;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _selectedNetwork = net;
                          _pinnedTopStationId = null;
                        });
                        Navigator.pop(sheetCtx);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? const Color(0xFFBFDBFE)
                                : const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFFE5E7EB),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                net == 'All Networks'
                                    ? Icons.ev_station_rounded
                                    : Icons.bolt_rounded,
                                size: 18,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF4B5563),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                net,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: const Color(0xFF111827),
                                ),
                              ),
                            ),
                            if (selected)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: Color(0xFF0038A8),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _matchesNetwork(EvChargingStation s) {
    final op = s.operatorName.toLowerCase();
    switch (_selectedNetwork) {
      case 'Statiq':
        return op.contains('statiq');
      case 'Ather Grid':
        return op.contains('ather');
      case 'Tata Power':
        return op.contains('tata');
      case 'Zeon':
        return op.contains('zeon');
      case 'Shell':
        return op.contains('shell');
      default:
        return true;
    }
  }

  List<EvChargingStation> _filteredStations() {
    final all = (_result?.stations ?? const <EvChargingStation>[])
        .where(_matchesNetwork)
        .toList();
    switch (_selectedFilter) {
      case 'Fast DC':
        return all.where((s) {
          final isLowPower2W = s.operatorName.toLowerCase().contains('ather') ||
              (s.powerKw != null && s.powerKw! <= 7.5);
          if (isLowPower2W) return false;
          if (s.powerKw != null && s.powerKw! >= 25) return true;
          return s.connectorTypes.any((c) {
            final l = c.toLowerCase();
            return l.contains('ccs') || l.contains('chademo');
          });
        }).toList();
      case 'AC / Slow':
        return all.where((s) {
          final isFourWheeler = s.vehicleTypes
                  .any((v) => v.toLowerCase().contains('4-wheeler')) ||
              !s.operatorName.toLowerCase().contains('ather');
          if (!isFourWheeler) return false;
          return s.isAcType2 || (s.powerKw != null && s.powerKw! < 25);
        }).toList();
      case '2W':
        return all
            .where((s) =>
                s.operatorName.toLowerCase().contains('ather') ||
                s.supportsTwoWheeler)
            .toList();
      default:
        return all;
    }
  }

  Widget _buildLocationBanner() {
    final hasError = _result?.hasError ?? false;
    final usedGps = _result?.usedGps ?? false;

    if (hasError) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFE11D48).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFE11D48).withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              color: Color(0xFFE11D48),
              size: 24,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _result?.locationNote ??
                    'Could not reach EV charging server. Please retry.',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: Color(0xFF111827),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _loadStations,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFE11D48),
                backgroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: const Color(0xFFE11D48).withValues(alpha: 0.35),
                  ),
                ),
              ),
              child: const Text(
                'Retry',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }

    if (!usedGps) {
      final status =
          _result?.locationStatus ?? GarageLocationStatus.unavailable;
      final String message;
      final String buttonLabel;
      final VoidCallback onAction;

      switch (status) {
        case GarageLocationStatus.serviceDisabled:
          message = 'Phone GPS is turned off';
          buttonLabel = 'Open GPS Settings';
          onAction = () async {
            await Geolocator.openLocationSettings();
          };
          break;
        case GarageLocationStatus.permissionDeniedForever:
          message = 'Location permission needed to find nearby EV chargers';
          buttonLabel = 'Allow in Settings';
          onAction = () async {
            await Geolocator.openAppSettings();
          };
          break;
        case GarageLocationStatus.permissionDenied:
          message = 'Location permission needed to find nearby EV chargers';
          buttonLabel = 'Allow';
          onAction = _loadStations;
          break;
        default:
          message = 'Turn on GPS to discover nearby EV charging stations';
          buttonLabel = 'Turn On';
          onAction = _loadStations;
          break;
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.location_off_outlined,
              color: Color(0xFFB45309),
              size: 21,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  color: Color(0xFF78350F),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFB45309),
                backgroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFFCD34D)),
                ),
              ),
              child: Text(
                buttonLabel,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: _showCityPickerSheet,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          children: [
            Icon(
              _selectedCity != null
                  ? Icons.location_city_rounded
                  : Icons.ev_station_rounded,
              color: const Color(0xFF059669),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'EV chargers within 25 km of ${_selectedCity?.name ?? 'My GPS Location'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Approx. road distance • Live traffic route may vary in Maps',
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 11,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ),
            ),
            if (_selectedCity != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: GestureDetector(
                  onTap: () {
                    setState(() => _selectedCity = null);
                    _loadStations();
                  },
                  child: const Text(
                    'GPS',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF047857),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Color(0xFF059669),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGpsRequiredCard() {
    final status = _result?.locationStatus ?? GarageLocationStatus.unavailable;
    final IconData icon;
    final String title;
    final String message;
    final String buttonLabel;
    final VoidCallback onPrimary;
    final bool showSecondaryRetry;

    switch (status) {
      case GarageLocationStatus.serviceDisabled:
        icon = Icons.location_off_rounded;
        title = 'Turn On GPS';
        message =
            'Turn on GPS to find EV chargers near your exact location';
        buttonLabel = 'Turn On GPS';
        onPrimary = () async {
          await Geolocator.openLocationSettings();
        };
        showSecondaryRetry = true;
        break;
      case GarageLocationStatus.permissionDeniedForever:
        icon = Icons.lock_outline_rounded;
        title = 'Grant Location Permission';
        message =
            'Location permission is required to find nearby EV chargers and calculate exact distances.';
        buttonLabel = 'Open App Settings';
        onPrimary = () async {
          await Geolocator.openAppSettings();
        };
        showSecondaryRetry = true;
        break;
      case GarageLocationStatus.permissionDenied:
        icon = Icons.my_location_rounded;
        title = 'Grant Location Permission';
        message =
            'Allow location access to find nearby EV chargers and calculate exact distances.';
        buttonLabel = 'Grant Location Permission';
        onPrimary = _loadStations;
        showSecondaryRetry = false;
        break;
      default:
        icon = Icons.gps_not_fixed_rounded;
        title = 'GPS Location Unavailable';
        message =
            'Could not detect your current GPS location. Ensure GPS is enabled and try again.';
        buttonLabel = 'Retry GPS';
        onPrimary = _loadStations;
        showSecondaryRetry = false;
        break;
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFFDE68A)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFFBEB),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 32,
                  color: const Color(0xFFB45309),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: Color(0xFF4B5563),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPrimary,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0038A8),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.my_location_rounded, size: 18),
                  label: Text(
                    buttonLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (showSecondaryRetry) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _loadStations,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _pinColorForStation(EvChargingStation station) {
    if (station.source == 'community' || station.source == 'verified_pin') {
      return const Color(0xFF0D9488);
    }
    final text = '${station.operatorName} ${station.name}'.toLowerCase();
    if (text.contains('statiq')) return const Color(0xFF059669);
    if (text.contains('ather')) return const Color(0xFF111827);
    if (text.contains('tata')) return const Color(0xFF0038A8);
    if (text.contains('zeon')) return const Color(0xFFD97706);
    if (text.contains('shell')) return const Color(0xFFDC2626);
    return const Color(0xFF0038A8);
  }

  void _onMapPinTap(TorqxMapPinItem item) {
    setState(() {
      _selectedStationKey = item.id;
      _pinnedTopStationId = item.id;
    });
    final match = _filteredStations()
        .where((s) => _stationKey(s) == item.id)
        .firstOrNull;
    if (match != null) {
      _loadRouteToStation(match);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_listScrollController.hasClients) return;
      _listScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final stations = _filteredStations();
    if (_pinnedTopStationId != null) {
      final idx =
          stations.indexWhere((s) => _stationKey(s) == _pinnedTopStationId);
      if (idx > 0) {
        final pinned = stations.removeAt(idx);
        stations.insert(0, pinned);
      }
    }
    final needsGpsGate = !_loading &&
        _selectedCity == null &&
        _result != null &&
        !_result!.usedGps &&
        !_result!.hasError;
    final userLat = _result?.userLat;
    final userLng = _result?.userLng;
    final mapPins = stations
        .where((s) => s.latitude != 0 && s.longitude != 0)
        .map(
          (s) => TorqxMapPinItem(
            id: _stationKey(s),
            latitude: s.latitude,
            longitude: s.longitude,
            color: _pinColorForStation(s),
            icon: Icons.bolt_rounded,
            label: s.name,
            operationalStatus: _stationLiveStatus[s.id],
          ),
        )
        .toList();

    return Scaffold(
      appBar: TorqXBrandHeader(
        title: 'EV Charging',
        showBackButton: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: _showAddChargerSheet,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF0038A8),
                backgroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text(
                'Add Charger',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: _loading ? null : _loadStations,
              icon: const Icon(Icons.my_location, color: Colors.white),
              tooltip: 'Refresh GPS',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ..._filters.map((f) {
                    final active = _selectedFilter == f;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        onTap: () => setState(() {
                          _selectedFilter = f;
                          _pinnedTopStationId = null;
                        }),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFF0038A8)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            f,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? Colors.white
                                  : const Color(0xFF374151),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                  InkWell(
                    onTap: _showNetworkPickerSheet,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedNetwork != 'All Networks'
                            ? const Color(0xFF0038A8)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _selectedNetwork == 'All Networks'
                                ? 'Network'
                                : _selectedNetwork,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _selectedNetwork != 'All Networks'
                                  ? Colors.white
                                  : const Color(0xFF374151),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: _selectedNetwork != 'All Networks'
                                ? Colors.white
                                : const Color(0xFF374151),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 14),
                        Text(
                          _selectedCity == null
                              ? 'Detecting your current GPS location...'
                              : 'Loading EV chargers in ${_selectedCity!.name}...',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                      ],
                    ),
                  )
                : needsGpsGate
                    ? _buildGpsRequiredCard()
                    : Column(
                        children: [
                          if (userLat != null && userLng != null)
                            TorqxSplitPinMap(
                              userLat: userLat,
                              userLng: userLng,
                              pins: mapPins,
                              selectedId: _selectedStationKey,
                              onPinTap: _onMapPinTap,
                              mapController: _mapController,
                              routePoints: _activeRoutePoints,
                              onRecenterGps: () {
                                if (_pinnedTopStationId != null) {
                                  setState(() => _pinnedTopStationId = null);
                                }
                              },
                            ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: _loadStations,
                              child: ListView(
                                controller: _listScrollController,
                                padding:
                                    const EdgeInsets.only(top: 6, bottom: 16),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                          child: _buildLocationBanner(),
                        ),
                        if (stations.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.ev_station_outlined,
                                  size: 44,
                                  color: Colors.grey.shade400,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  (_result?.usedGps ?? false)
                                      ? ((_result?.stations.isEmpty ?? true)
                                          ? 'No EV charging stations added in this area yet'
                                          : 'No EV charging stations found for this filter nearby.')
                                      : 'Enable GPS to see nearby EV charging stations.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.grey.shade700,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _loadStations,
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Refresh'),
                                    ),
                                    if (_result?.usedGps ?? false)
                                      ElevatedButton.icon(
                                        onPressed: _showAddChargerSheet,
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF0038A8),
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: const Icon(
                                          Icons.add_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Add Charger'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        else
                          ...stations.map(_buildStationCard),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddChargerSheet() async {
    final nameCtrl = TextEditingController();
    final linkCtrl = TextEditingController();
    String selectedType = 'Fast DC';
    double? gpsLat;
    double? gpsLng;
    bool usingGps = false;
    bool fetchingGps = false;
    bool submitting = false;
    String? errorMsg;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.of(sheetCtx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD1D5DB),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Add Missing EV Charger',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Paste a Google Maps link or use your current GPS.',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Station Name',
                        hintText: 'e.g. BESCOM Sub-Station / Tata Power',
                        filled: true,
                        fillColor: const Color(0xFFF9FAFB),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: linkCtrl,
                      enabled: !usingGps,
                      decoration: InputDecoration(
                        labelText: 'Google Maps Link',
                        hintText: 'https://maps.app.goo.gl/...',
                        filled: true,
                        fillColor: const Color(0xFFF9FAFB),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: fetchingGps
                              ? null
                              : () async {
                                  setModalState(() {
                                    fetchingGps = true;
                                    errorMsg = null;
                                  });
                                  final pos = await EvChargingService.instance
                                      .getCurrentGpsPosition();
                                  if (!sheetCtx.mounted) return;
                                  if (pos != null) {
                                    setModalState(() {
                                      gpsLat = pos.latitude;
                                      gpsLng = pos.longitude;
                                      usingGps = true;
                                      fetchingGps = false;
                                    });
                                  } else {
                                    setModalState(() {
                                      fetchingGps = false;
                                      errorMsg =
                                          'Could not get GPS lock. Please paste a Google Maps link.';
                                    });
                                  }
                                },
                          icon: Icon(
                            usingGps
                                ? Icons.check_circle_rounded
                                : Icons.my_location_rounded,
                            size: 16,
                            color: usingGps
                                ? const Color(0xFF059669)
                                : const Color(0xFF0038A8),
                          ),
                          label: Text(
                            fetchingGps
                                ? 'Getting GPS...'
                                : (usingGps
                                    ? 'Using Current GPS'
                                    : 'Use Current GPS'),
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        if (usingGps) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => setModalState(() {
                              usingGps = false;
                              gpsLat = null;
                              gpsLng = null;
                            }),
                            child: const Text('Clear GPS'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Charger Type',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: ['Fast DC', 'AC Type 2', '2-Wheeler'].map((t) {
                        final active = selectedType == t;
                        return ChoiceChip(
                          label: Text(t),
                          selected: active,
                          onSelected: (_) =>
                              setModalState(() => selectedType = t),
                          selectedColor: const Color(0xFF0038A8),
                          backgroundColor: const Color(0xFFF3F4F6),
                          side: BorderSide.none,
                          showCheckmark: false,
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: active
                                ? Colors.white
                                : const Color(0xFF374151),
                          ),
                        );
                      }).toList(),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorMsg!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFFE11D48),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: submitting
                            ? null
                            : () async {
                                final name = nameCtrl.text.trim();
                                final link = linkCtrl.text.trim();
                                if (name.isEmpty) {
                                  setModalState(
                                    () => errorMsg = 'Enter a station name.',
                                  );
                                  return;
                                }
                                if (!usingGps && link.isEmpty) {
                                  setModalState(
                                    () => errorMsg =
                                        'Paste a Google Maps link or tap Use Current GPS.',
                                  );
                                  return;
                                }
                                setModalState(() {
                                  submitting = true;
                                  errorMsg = null;
                                });
                                final res = await EvChargingService.instance
                                    .submitStation(
                                  name: name,
                                  mapsUrl: usingGps ? null : link,
                                  latitude: gpsLat,
                                  longitude: gpsLng,
                                  chargerType: selectedType,
                                );
                                if (!sheetCtx.mounted) return;
                                if (res.success) {
                                  Navigator.of(sheetCtx).pop(true);
                                } else {
                                  setModalState(() {
                                    submitting = false;
                                    errorMsg = res.error;
                                  });
                                }
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0038A8),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          submitting ? 'Saving...' : 'Save Charger',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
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

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Submitted for review! Your charger will appear on the map once verified by our team.',
          ),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );
    }
  }

  String _stationKey(EvChargingStation station) =>
      station.id.isNotEmpty
          ? station.id
          : '${station.latitude}_${station.longitude}';

  Future<void> _toggleStationAccordion(EvChargingStation station) async {
    final key = _stationKey(station);
    if (_expandedStationKey == key) {
      setState(() => _expandedStationKey = null);
      return;
    }

    setState(() {
      _expandedStationKey = key;
      _stationDetailErrors.remove(key);
    });

    if (_stationDetailsCache.containsKey(key)) return;

    final numericId = station.numericId;
    if (numericId == null) {
      _stationDetailsCache[key] = EvStationDetail(
        name: station.name,
        operatorName: station.operatorName,
        address: station.address,
        isOpen: 'Open Now',
        operationalTime: '24 hours',
        chargers: [
          EvChargerDetail(
            chargerName: '${station.operatorName} Charger',
            type: station.isFastDc ? 'DC' : 'AC',
            powerRating: station.powerKw,
            connectors: (station.connectorTypes.isNotEmpty
                    ? station.connectorTypes
                    : const ['Type 2 AC'])
                .asMap()
                .entries
                .map(
                  (e) => EvConnectorDetail(
                    displayId: e.key + 1,
                    connectorType: e.value,
                    availability: true,
                    status: 'available',
                  ),
                )
                .toList(),
          ),
        ],
      );
      if (mounted) setState(() {});
      return;
    }

    setState(() => _loadingStationKey = key);
    try {
      final detail = await EvChargingService.instance.fetchStationDetails(numericId);
      if (!mounted) return;
      final status = _deriveStationStatus(detail);
      setState(() {
        _stationDetailsCache[key] = detail;
        _stationLiveStatus[station.id] = status;
        if (_loadingStationKey == key) _loadingStationKey = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _stationDetailErrors[key] =
            'Could not fetch live gun status right now. Tap Directions to navigate.';
        if (_loadingStationKey == key) _loadingStationKey = null;
      });
    }
  }

  Widget _buildInlineExpandedDetails(EvChargingStation station, String key) {
    final isLoading = _loadingStationKey == key;
    final detail = _stationDetailsCache[key];
    final errorMsg = _stationDetailErrors[key];

    if (isLoading && detail == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 22, color: Color(0xFFE5E7EB)),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text(
                  'Fetching live charger & gun status...',
                  style: TextStyle(
                    color: Color(0xFF6B7280),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final isOpen = detail?.isOpen ?? 'Open Now';
    final operationalTime = detail?.operationalTime ?? '24 hours';
    final chargers = detail?.chargers ?? const <EvChargerDetail>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 22, color: Color(0xFFE5E7EB)),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.circle,
                    size: 8,
                    color: Color(0xFF10B981),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isOpen,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              operationalTime,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF374151),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (errorMsg != null && chargers.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              errorMsg,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF991B1B)),
            ),
          )
        else ...[
          ...chargers.map(_buildChargerBlock),
          if (chargers.any(
            (c) =>
                (c.priceWithCurrency ?? '').trim().isNotEmpty &&
                (c.price ?? 0) > 0,
          ))
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                '* Approximate price • Actual tariff may vary on the operator’s app.',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildChargerBlock(EvChargerDetail charger) {
    final powerLabel = charger.powerRating != null
        ? '${charger.type} | ${charger.powerRating! % 1 == 0 ? charger.powerRating!.toInt() : charger.powerRating!.toStringAsFixed(1)} kW'
        : charger.type;
    final tariffText = (charger.priceWithCurrency ?? '').trim();
    final hasTariff = tariffText.isNotEmpty && (charger.price ?? 0) > 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            charger.chargerName,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                powerLabel,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0038A8),
                ),
              ),
              if (hasTariff)
                Text(
                  '$tariffText / kWh',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
          if (charger.connectors.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: charger.connectors.map(_buildConnectorGunCard).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConnectorGunCard(EvConnectorDetail conn) {
    final Color bg;
    final Color border;
    final Color fg;
    final String statusLabel;

    if (conn.availability) {
      bg = const Color(0xFFECFDF5);
      border = const Color(0xFFA7F3D0);
      fg = const Color(0xFF059669);
      statusLabel = 'Available';
    } else if (conn.status == 'charging') {
      bg = const Color(0xFFEFF6FF);
      border = const Color(0xFFBFDBFE);
      fg = const Color(0xFF1D4ED8);
      statusLabel = 'Charging';
    } else {
      bg = const Color(0xFFFEF2F2);
      border = const Color(0xFFFECACA);
      fg = const Color(0xFFDC2626);
      statusLabel = conn.status == 'faulted'
          ? (conn.errorMessage.isNotEmpty
              ? 'Faulted · ${conn.errorMessage}'
              : 'Faulted')
          : (conn.errorMessage.isNotEmpty ? conn.errorMessage : 'Unavailable');
    }

    return Container(
      width: 155,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Connector ${conn.displayId}',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF4B5563),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            conn.connectorType,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            statusLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDistanceLabel(double distanceKm) {
    final cityName = _selectedCity?.name.trim();
    final hasRemoteCity = cityName != null && cityName.isNotEmpty;
    if (distanceKm < 1.0) {
      final meters = (distanceKm * 1000).round();
      return hasRemoteCity ? '~$meters m from $cityName' : '~$meters m away';
    }
    final km = distanceKm.toStringAsFixed(1);
    return hasRemoteCity ? '~$km km from $cityName' : '~$km km away';
  }

  Widget _buildStationCard(EvChargingStation station) {
    final key = _stationKey(station);
    final isExpanded = _expandedStationKey == key;
    final isSelected = _selectedStationKey == key;
    final cachedDetail = _stationDetailsCache[key];
    final detailAddr = (cachedDetail?.address ?? '').trim();
    final displayAddress = detailAddr.isNotEmpty ? detailAddr : station.address;
    final connectorLabel = station.connectorTypes.isNotEmpty
        ? '${station.connectorTypes.join(' • ')}${station.powerKw != null ? ' (${station.powerKw! % 1 == 0 ? station.powerKw!.toInt() : station.powerKw!.toStringAsFixed(1)} kW)' : ''}'
        : 'Type 2 AC';

    return Container(
      key: _cardKeys.putIfAbsent(key, () => GlobalKey()),
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSelected
              ? const Color(0xFF0038A8)
              : (isExpanded ? const Color(0xFF93C5FD) : const Color(0xFFE5E7EB)),
          width: isSelected ? 1.6 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: () {
          setState(() => _selectedStationKey = key);
          _loadRouteToStation(station);
          if (station.latitude != 0 && station.longitude != 0) {
            try {
              final z = _mapController.camera.zoom;
              _mapController.move(
                LatLng(station.latitude, station.longitude),
                z < 14.0 ? 14.5 : z,
              );
            } catch (_) {}
          }
          _toggleStationAccordion(station);
        },
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          station.name,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111827),
                          ),
                        ),
                        if (station.source == 'community' ||
                            station.source == 'verified_pin')
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFCCFBF1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.verified_rounded,
                                  size: 12,
                                  color: Color(0xFF0D9488),
                                ),
                                SizedBox(width: 3),
                                Text(
                                  'Verified Pin',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_stationLiveStatus[station.id] == 'faulted')
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 12,
                                  color: Color(0xFFDC2626),
                                ),
                                SizedBox(width: 3),
                                Text(
                                  'Faulted',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_stationLiveStatus[station.id] == 'charging')
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                EvSocketIcon(
                                  size: 13,
                                  color: Color(0xFFB45309),
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Charging',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (station.distanceKm != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.near_me_rounded,
                            size: 13,
                            color: Color(0xFF0038A8),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            _formatDistanceLabel(station.distanceKm!),
                            style: const TextStyle(
                              color: Color(0xFF0038A8),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (station.distanceKm != null) const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (displayAddress.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              displayAddress,
              style: const TextStyle(
                color: Color(0xFF4B5563),
                fontSize: 13,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.bolt_rounded,
                            size: 14,
                            color: Color(0xFF059669),
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              connectorLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (station.is24x7)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '24/7',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: const Color(0xFF0038A8),
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: () =>
                      EvChargingService.instance.openDirections(station),
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.directions_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Directions',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: isExpanded
                ? _buildInlineExpandedDetails(station, key)
                : const SizedBox.shrink(),
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _IndiaCityPickerSheet extends StatefulWidget {
  final List<_IndiaEvCity> cities;
  final _IndiaEvCity? selectedCity;

  const _IndiaCityPickerSheet({
    required this.cities,
    required this.selectedCity,
  });

  @override
  State<_IndiaCityPickerSheet> createState() => _IndiaCityPickerSheetState();
}

class _IndiaCityPickerSheetState extends State<_IndiaCityPickerSheet> {
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filteredCities = query.isEmpty
        ? widget.cities
        : widget.cities
            .where(
              (c) =>
                  c.name.toLowerCase().contains(query) ||
                  c.state.toLowerCase().contains(query),
            )
            .toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Check EV Chargers Across India',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search Indian city or highway hub...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  filled: true,
                  fillColor: const Color(0xFFF3F4F6),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: widget.selectedCity == null
                    ? const Color(0xFFECFDF5)
                    : null,
                leading: const Icon(
                  Icons.my_location_rounded,
                  color: Color(0xFF059669),
                ),
                title: const Text(
                  'My GPS Location',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: Color(0xFF111827),
                  ),
                ),
                subtitle: const Text(
                  'Use live device GPS coordinates',
                  style: TextStyle(fontSize: 12),
                ),
                trailing: widget.selectedCity == null
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF059669),
                      )
                    : null,
                onTap: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  Navigator.pop(context, (useGps: true, city: null));
                },
              ),
              const Divider(height: 14),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: filteredCities.length,
                  itemBuilder: (_, i) {
                    final city = filteredCities[i];
                    final isSelected = widget.selectedCity?.name == city.name;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      tileColor: isSelected ? const Color(0xFFECFDF5) : null,
                      leading: const Icon(
                        Icons.location_city_rounded,
                        size: 20,
                        color: Color(0xFF4B5563),
                      ),
                      title: Text(
                        city.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        city.state,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: isSelected
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF059669),
                            )
                          : null,
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.pop(context, (useGps: false, city: city));
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _IndiaEvCity {
  final String name;
  final String state;
  final double lat;
  final double lng;

  const _IndiaEvCity(this.name, this.state, this.lat, this.lng);
}
