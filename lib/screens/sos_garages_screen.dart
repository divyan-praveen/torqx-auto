import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../services/garage_finder_service.dart';
import '../services/route_service.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_split_pin_map.dart';

class SosGaragesScreen extends StatefulWidget {
  const SosGaragesScreen({super.key});

  @override
  State<SosGaragesScreen> createState() => SosGaragesScreenState();
}

class SosGaragesScreenState extends State<SosGaragesScreen>
    with WidgetsBindingObserver {
  GarageSearchResult? _result;
  bool _loading = true;
  String? _selectedGarageId;
  String? _pinnedTopGarageId;
  List<LatLng> _activeRoutePoints = const [];
  final MapController _mapController = MapController();
  final ScrollController _listScrollController = ScrollController();
  final Map<String, GlobalKey> _cardKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadGarages();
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
        _result?.locationStatus != GarageLocationStatus.ready) {
      _loadGarages();
    }
  }

  void refreshIfEmpty() {
    if (!_loading && (_result == null || _result!.garages.isEmpty)) {
      _loadGarages();
    }
  }

  Future<void> _loadGarages() async {
    setState(() {
      _loading = true;
      _activeRoutePoints = const [];
      _selectedGarageId = null;
      _pinnedTopGarageId = null;
    });
    final res = await GarageFinderService.instance.findNearbyGarages();
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
  }

  Future<void> _loadRouteToGarage(NearbyGarage g) async {
    final userLat = _result?.userLat;
    final userLng = _result?.userLng;
    final gLat = g.latitude;
    final gLng = g.longitude;
    if (userLat == null ||
        userLng == null ||
        gLat == null ||
        gLng == null ||
        gLat == 0 ||
        gLng == 0) {
      return;
    }
    final targetId = _garagePinId(g);
    final pts = await RouteService.instance.fetchDrivingRoute(
      userLat,
      userLng,
      gLat,
      gLng,
    );
    if (!mounted || _selectedGarageId != targetId) return;
    setState(() => _activeRoutePoints = pts);
  }

  List<({IconData icon, String label})> _parseVehicleCategoryBadges(String raw) {
    final lower = raw.toLowerCase();
    final badges = <({IconData icon, String label})>[];
    if (lower.contains('2-wheeler') ||
        lower.contains('2 wheeler') ||
        lower.contains('2w') ||
        lower.contains('bike') ||
        lower.contains('scooter')) {
      badges.add((icon: Icons.two_wheeler_rounded, label: '2-Wheeler'));
    }
    if (lower.contains('3-wheeler') ||
        lower.contains('3 wheeler') ||
        lower.contains('3w') ||
        lower.contains('auto') ||
        lower.contains('rickshaw')) {
      badges.add((icon: Icons.electric_rickshaw_rounded, label: '3-Wheeler'));
    }
    if (lower.contains('4-wheeler') ||
        lower.contains('4 wheeler') ||
        lower.contains('4w') ||
        lower.contains('car') ||
        lower.contains('suv')) {
      badges.add((icon: Icons.directions_car_rounded, label: '4-Wheeler'));
    }
    if (lower.contains('6-wheeler') ||
        lower.contains('6 wheeler') ||
        lower.contains('6w') ||
        lower.contains('commercial') ||
        lower.contains('truck') ||
        lower.contains('heavy')) {
      badges.add((icon: Icons.local_shipping_rounded, label: '6-Wheeler'));
    }
    if (badges.isEmpty && raw.trim().isNotEmpty) {
      badges.add((icon: Icons.build_circle_outlined, label: raw.trim()));
    }
    return badges;
  }

  Widget _buildLocationBanner({
    required bool usedGps,
    required bool hasError,
    required bool isEmpty,
  }) {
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
                    'Could not reach server. Check your internet connection and retry.',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: Color(0xFF111827),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _loadGarages,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFE11D48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: const Color(0xFFE11D48).withValues(alpha: 0.35),
                  ),
                ),
              ),
              child: const Text(
                'Retry',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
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
          message = 'Location permission needed to calculate distance';
          buttonLabel = 'Allow in Settings';
          onAction = () async {
            await Geolocator.openAppSettings();
          };
          break;
        case GarageLocationStatus.permissionDenied:
          message = 'Location permission needed to calculate distance';
          buttonLabel = 'Allow';
          onAction = _loadGarages;
          break;
        default:
          message = 'Location off — turn on GPS to sort by nearest garage';
          buttonLabel = 'Turn On';
          onAction = _loadGarages;
          break;
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFFCD34D)),
                ),
              ),
              child: Text(
                buttonLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.my_location_rounded,
            color: Color(0xFF0038A8),
            size: 20,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Sorted by nearest • Approx. road distance',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: Color(0xFF1E3A8A),
              ),
            ),
          ),
          if (isEmpty)
            TextButton(
              onPressed: _loadGarages,
              child: const Text('Retry'),
            ),
        ],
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
            'Turn on GPS to find nearby SOS garages and calculate exact road distances.';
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
            'Location permission is required to find nearby SOS garages and calculate exact distances.';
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
            'Allow location access to find nearby SOS garages and calculate exact distances.';
        buttonLabel = 'Grant Location Permission';
        onPrimary = _loadGarages;
        showSecondaryRetry = false;
        break;
      default:
        icon = Icons.gps_not_fixed_rounded;
        title = 'GPS Location Unavailable';
        message =
            'Could not detect your current GPS location. Ensure GPS is enabled and try again.';
        buttonLabel = 'Retry GPS';
        onPrimary = _loadGarages;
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
                  onPressed: _loadGarages,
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

  String _formatDistanceLabel(double distanceKm) {
    if (distanceKm < 1.0) {
      final meters = (distanceKm * 1000).round();
      return '~$meters m away';
    }
    return '~${distanceKm.toStringAsFixed(1)} km away';
  }

  String _garagePinId(NearbyGarage g) =>
      g.id > 0 ? 'g-${g.id}' : '${g.name}_${g.latitude}_${g.longitude}';

  void _onMapPinTap(TorqxMapPinItem item) {
    setState(() {
      _selectedGarageId = item.id;
      _pinnedTopGarageId = item.id;
    });
    final garages = _result?.garages ?? const <NearbyGarage>[];
    final match = garages.where((g) => _garagePinId(g) == item.id).firstOrNull;
    if (match != null) {
      _loadRouteToGarage(match);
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
    final garages = [...(_result?.garages ?? const <NearbyGarage>[])];
    if (_pinnedTopGarageId != null) {
      final idx = garages.indexWhere((g) => _garagePinId(g) == _pinnedTopGarageId);
      if (idx > 0) {
        final pinned = garages.removeAt(idx);
        garages.insert(0, pinned);
      }
    }
    final hasError = _result?.hasError ?? false;
    final usedGps = _result?.usedGps ?? false;
    final needsGpsGate =
        !_loading && _result != null && !usedGps && !hasError;
    final userLat = _result?.userLat;
    final userLng = _result?.userLng;
    final mapPins = garages
        .where(
          (g) =>
              g.latitude != null &&
              g.longitude != null &&
              g.latitude != 0 &&
              g.longitude != 0,
        )
        .map(
          (g) => TorqxMapPinItem(
            id: _garagePinId(g),
            latitude: g.latitude!,
            longitude: g.longitude!,
            color: g.isVerified
                ? const Color(0xFF059669)
                : const Color(0xFFE11D48),
            icon: Icons.car_repair_rounded,
            label: g.name,
          ),
        )
        .toList();

    return Scaffold(
      appBar: TorqXBrandHeader(
        title: 'SOS Breakdown Garages',
        showBackButton: false,
        trailing: IconButton(
          onPressed: _loading ? null : _loadGarages,
          icon: const Icon(Icons.my_location, color: Colors.white),
          tooltip: 'Refresh GPS',
        ),
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text(
                    'Detecting your current GPS location...',
                    style: TextStyle(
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
                        selectedId: _selectedGarageId,
                        onPinTap: _onMapPinTap,
                        mapController: _mapController,
                        routePoints: _activeRoutePoints,
                        initialExpanded: false,
                        onRecenterGps: () {
                          if (_pinnedTopGarageId != null) {
                            setState(() => _pinnedTopGarageId = null);
                          }
                        },
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _loadGarages,
                        child: ListView(
                          controller: _listScrollController,
                          padding: const EdgeInsets.only(bottom: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                    child: _buildLocationBanner(
                      usedGps: usedGps,
                      hasError: hasError,
                      isEmpty: garages.isEmpty,
                    ),
                  ),
                  if (garages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Column(
                        children: [
                          Text(
                            hasError
                                ? 'Could not load garages right now.'
                                : 'No nearby garages found right now. Pull to refresh.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade700),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _loadGarages,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  else
                    ...garages.map((g) {
                      final badges =
                          _parseVehicleCategoryBadges(g.vehicleCategories);
                      final pinId = _garagePinId(g);
                      final isSelected = _selectedGarageId == pinId;
                      return GestureDetector(
                        key: _cardKeys.putIfAbsent(pinId, () => GlobalKey()),
                        onTap: () {
                          setState(() => _selectedGarageId = pinId);
                          _loadRouteToGarage(g);
                          if (g.latitude != null &&
                              g.longitude != null &&
                              g.latitude != 0 &&
                              g.longitude != 0) {
                            try {
                              final z = _mapController.camera.zoom;
                              _mapController.move(
                                LatLng(g.latitude!, g.longitude!),
                                z < 14.0 ? 14.5 : z,
                              );
                            } catch (_) {}
                          }
                        },
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF0038A8)
                                  : const Color(0xFFE5E7EB),
                              width: isSelected ? 1.6 : 1.0,
                            ),
                          ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        g.name,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      if (g.isVerified)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFECFDF5),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.check_circle_rounded,
                                                size: 12,
                                                color: Color(0xFF059669),
                                              ),
                                              SizedBox(width: 3),
                                              Text(
                                                'Verified',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF059669),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (g.distanceKm != null) ...[
                                  const SizedBox(width: 8),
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
                                          _formatDistanceLabel(g.distanceKm!),
                                          style: const TextStyle(
                                            color: Color(0xFF0038A8),
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              g.address,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF4B5563),
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (g.phone.trim().isNotEmpty) ...[
                                      Tooltip(
                                        message: 'Call Garage',
                                        child: InkWell(
                                          onTap: () => GarageFinderService
                                              .instance
                                              .callGarage(g.phone),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          child: Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFECFDF5),
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                              border: Border.all(
                                                color: const Color(0xFFA7F3D0),
                                              ),
                                            ),
                                            alignment: Alignment.center,
                                            child: const Icon(
                                              Icons.call_rounded,
                                              size: 19,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Tooltip(
                                      message: 'Directions',
                                      child: InkWell(
                                        onTap: () => GarageFinderService
                                            .instance
                                            .navigateToGarage(g),
                                        borderRadius: BorderRadius.circular(11),
                                        child: Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0038A8),
                                            borderRadius:
                                                BorderRadius.circular(11),
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.north_east_rounded,
                                            size: 20,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: Wrap(
                                      alignment: WrapAlignment.end,
                                      spacing: 5,
                                      runSpacing: 4,
                                      children: badges
                                          .map(
                                            (b) => Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF3F4F6),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    b.icon,
                                                    size: 13,
                                                    color:
                                                        const Color(0xFF374151),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    b.label,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Color(0xFF374151),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      );
                    }),
                ],
              ),
            ),
            ),
          ],
        ),
    );
  }
}
