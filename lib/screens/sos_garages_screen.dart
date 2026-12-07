import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/garage_finder_service.dart';
import '../widgets/torqx_brand_header.dart';

class SosGaragesScreen extends StatefulWidget {
  const SosGaragesScreen({super.key});

  @override
  State<SosGaragesScreen> createState() => SosGaragesScreenState();
}

class SosGaragesScreenState extends State<SosGaragesScreen>
    with WidgetsBindingObserver {
  GarageSearchResult? _result;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadGarages();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    setState(() => _loading = true);
    final res = await GarageFinderService.instance.findNearbyGarages(
      onPreliminaryResult: (prelim) {
        if (!mounted) return;
        setState(() {
          _result = prelim;
          _loading = false;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
          Expanded(
            child: Text(
              _result?.locationNote ?? 'Sorted by nearest garage',
              style: const TextStyle(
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

  @override
  Widget build(BuildContext context) {
    final garages = _result?.garages ?? const <NearbyGarage>[];
    final hasError = _result?.hasError ?? false;
    final usedGps = _result?.usedGps ?? false;

    return Scaffold(
      appBar: TorqXBrandHeader(
        showBackButton: false,
        trailing: IconButton(
          onPressed: _loading ? null : _loadGarages,
          icon: const Icon(Icons.my_location, color: Colors.white),
          tooltip: 'Refresh GPS',
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadGarages,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'SOS Breakdown Garages',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildLocationBanner(
                    usedGps: usedGps,
                    hasError: hasError,
                    isEmpty: garages.isEmpty,
                  ),
                  const SizedBox(height: 16),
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
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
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
                                          '${g.distanceKm!.toStringAsFixed(1)} km away',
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
                            const SizedBox(height: 6),
                            Text(
                              g.address,
                              style: const TextStyle(
                                color: Color(0xFF4B5563),
                                fontSize: 13,
                              ),
                            ),
                            if (badges.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: badges
                                    .map(
                                      (b) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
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
                                              size: 14,
                                              color: const Color(0xFF374151),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              b.label,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF374151),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: g.phone.isEmpty
                                        ? null
                                        : () => GarageFinderService.instance
                                            .callGarage(g.phone),
                                    icon: const Icon(
                                      Icons.call_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Call'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () => GarageFinderService
                                        .instance
                                        .navigateToGarage(g),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF0038A8),
                                    ),
                                    icon: const Icon(
                                      Icons.directions_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Directions'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
