import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/ev_charging_service.dart';
import '../services/garage_finder_service.dart';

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
    'AC Type 2',
    '2-Wheeler',
  ];

  EvChargingResult? _result;
  bool _loading = true;
  String _selectedFilter = 'All';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStations();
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
      _loadStations();
    }
  }

  Future<void> _loadStations() async {
    setState(() => _loading = true);
    final res = await EvChargingService.instance.findNearbyStations(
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

  List<EvChargingStation> _filteredStations() {
    final all = _result?.stations ?? const <EvChargingStation>[];
    switch (_selectedFilter) {
      case 'Fast DC':
        return all.where((s) => s.isFastDc).toList();
      case 'AC Type 2':
        return all.where((s) => s.isAcType2).toList();
      case '2-Wheeler':
        return all.where((s) => s.supportsTwoWheeler).toList();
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.ev_station_rounded,
            color: Color(0xFF059669),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _result?.locationNote ?? 'Sorted by nearest EV charging station',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: Color(0xFF065F46),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stations = _filteredStations();

    return Scaffold(
      appBar: AppBar(
        title: const Text('EV Charging Stations'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadStations,
            icon: const Icon(Icons.my_location),
            tooltip: 'Refresh GPS',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _filters.map((f) {
                  final active = _selectedFilter == f;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f),
                      selected: active,
                      onSelected: (_) => setState(() => _selectedFilter = f),
                      selectedColor: const Color(0xFF0038A8),
                      backgroundColor: const Color(0xFFF3F4F6),
                      side: BorderSide.none,
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: active ? Colors.white : const Color(0xFF374151),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadStations,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _buildLocationBanner(),
                        const SizedBox(height: 14),
                        if (stations.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Column(
                              children: [
                                Text(
                                  (_result?.usedGps ?? false)
                                      ? 'No EV charging stations found for this filter nearby.'
                                      : 'Enable GPS to see nearby EV charging stations.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.grey.shade700),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _loadStations,
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Refresh'),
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
    );
  }

  Widget _buildStationCard(EvChargingStation station) {
    final connectorLabel = station.powerKw != null
        ? '${station.connectorTypes.isNotEmpty ? station.connectorTypes.first : 'EV'} • ${station.powerKw! % 1 == 0 ? station.powerKw!.toInt() : station.powerKw!.toStringAsFixed(1)} kW'
        : (station.connectorTypes.isNotEmpty
            ? station.connectorTypes.join(' • ')
            : 'Type 2 AC');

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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      station.name,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    if (station.operatorName.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        station.operatorName,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (station.distanceKm != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                        '${station.distanceKm!.toStringAsFixed(1)} km away',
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
            station.address,
            style: const TextStyle(
              color: Color(0xFF4B5563),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    Text(
                      connectorLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
              ),
              if (station.is24x7)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () =>
                  EvChargingService.instance.openDirections(station),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0038A8),
              ),
              icon: const Icon(Icons.directions_rounded, size: 18),
              label: const Text('Directions'),
            ),
          ),
        ],
      ),
    );
  }
}
