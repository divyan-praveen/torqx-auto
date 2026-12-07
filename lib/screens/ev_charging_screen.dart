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
    'Statiq',
    'Ather Grid',
    'Tata Power',
    'Zeon',
    'Shell',
    'Fast DC',
    '2-Wheeler',
  ];

  EvChargingResult? _result;
  bool _loading = true;
  String _selectedFilter = 'All';
  _IndiaEvCity? _selectedCity;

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
    final city = _selectedCity;
    final res = await EvChargingService.instance.findNearbyStations(
      customLat: city?.lat,
      customLng: city?.lng,
      customLabel: city?.name,
      onPreliminaryResult: city != null
          ? null
          : (prelim) {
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

  Future<void> _showCityPickerSheet() async {
    final searchCtrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final query = searchCtrl.text.trim().toLowerCase();
            final filteredCities = query.isEmpty
                ? _panIndiaCities
                : _panIndiaCities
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
                    bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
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
                        controller: searchCtrl,
                        onChanged: (_) => setModalState(() {}),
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
                        tileColor: _selectedCity == null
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
                        trailing: _selectedCity == null
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF059669),
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          if (_selectedCity != null) {
                            setState(() => _selectedCity = null);
                            _loadStations();
                          }
                        },
                      ),
                      const Divider(height: 14),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          itemCount: filteredCities.length,
                          itemBuilder: (_, i) {
                            final city = filteredCities[i];
                            final isSelected =
                                _selectedCity?.name == city.name;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              tileColor: isSelected
                                  ? const Color(0xFFECFDF5)
                                  : null,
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
                                Navigator.pop(sheetCtx);
                                setState(() => _selectedCity = city);
                                _loadStations();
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
          },
        );
      },
    );
    searchCtrl.dispose();
  }

  bool _isFuelStationOperator(EvChargingStation s) {
    final combined = '${s.operatorName} ${s.name}'.toLowerCase();
    return combined.contains('shell') ||
        combined.contains('indianoil') ||
        combined.contains('indian oil') ||
        combined.contains('bpcl') ||
        combined.contains('edrive') ||
        combined.contains('jio-bp') ||
        combined.contains('reliance bp') ||
        combined.contains('hpcl');
  }

  List<EvChargingStation> _filteredStations() {
    final all = _result?.stations ?? const <EvChargingStation>[];
    switch (_selectedFilter) {
      case 'Statiq':
        return all
            .where((s) => s.operatorName.toLowerCase().contains('statiq'))
            .toList();
      case 'Ather Grid':
        return all
            .where((s) => s.operatorName.toLowerCase().contains('ather'))
            .toList();
      case 'Tata Power':
        return all
            .where((s) => s.operatorName.toLowerCase().contains('tata'))
            .toList();
      case 'Zeon':
        return all
            .where((s) => s.operatorName.toLowerCase().contains('zeon'))
            .toList();
      case 'Shell':
        return all
            .where((s) => s.operatorName.toLowerCase().contains('shell'))
            .toList();
      case 'Fast DC':
        return all.where((s) => s.isFastDc).toList();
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

    return InkWell(
      onTap: _showCityPickerSheet,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
              child: Text(
                _result?.locationNote ??
                    'Showing EV chargers within 25 km of ${_selectedCity?.name ?? 'My Location'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  color: Color(0xFF065F46),
                ),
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

  @override
  Widget build(BuildContext context) {
    final stations = _filteredStations();

    return Scaffold(
      appBar: AppBar(
        title: const Text('EV Charging Stations'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: _showAddChargerSheet,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF0038A8),
                backgroundColor: const Color(0xFFEFF6FF),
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
          ),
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
          content: Text('EV charger added to TorqX map!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _loadStations();
    }
  }

  Future<void> _showStationDetailSheet(EvChargingStation station) async {
    final numericId = station.numericId;
    final Future<EvStationDetail> detailFuture = numericId != null
        ? EvChargingService.instance.fetchStationDetails(numericId)
        : Future.value(
            EvStationDetail(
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
            ),
          );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollController) {
            return FutureBuilder<EvStationDetail>(
              future: detailFuture,
              builder: (context, snapshot) {
                return Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1D5DB),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Expanded(
                      child: snapshot.connectionState == ConnectionState.waiting
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(32),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(),
                                    SizedBox(height: 14),
                                    Text(
                                      'Fetching live charger & gun status...',
                                      style: TextStyle(
                                        color: Color(0xFF6B7280),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _buildDetailSheetBody(
                              station,
                              snapshot.data,
                              snapshot.error,
                              scrollController,
                            ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => EvChargingService.instance
                                .openDirections(station),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0038A8),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.directions_rounded, size: 19),
                            label: const Text(
                              'Directions',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildDetailSheetBody(
    EvChargingStation station,
    EvStationDetail? detail,
    Object? error,
    ScrollController scrollController,
  ) {
    final name = detail?.name ?? station.name;
    final operatorName = detail?.operatorName.isNotEmpty == true
        ? detail!.operatorName
        : station.operatorName;
    final address =
        detail?.address.isNotEmpty == true ? detail!.address : station.address;
    final isOpen = detail?.isOpen ?? 'Open Now';
    final operationalTime = detail?.operationalTime ?? '24 hours';
    final rating = detail?.rating;
    final reviewCount = detail?.reviewCount ?? 0;
    final externalId = detail?.externalId;
    final chargers = detail?.chargers ?? const <EvChargerDetail>[];

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (operatorName.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  operatorName,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            if (externalId != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'ID · $externalId',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ),
            if (rating != null && rating > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      reviewCount > 0
                          ? '${rating.toStringAsFixed(2)} ($reviewCount)'
                          : rating.toStringAsFixed(1),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          name,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
        const SizedBox(height: 8),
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
        if (address.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            address,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF4B5563),
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (error != null && chargers.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Could not fetch live gun status right now. Tap Directions to navigate.',
              style: TextStyle(fontSize: 13, color: Color(0xFF991B1B)),
            ),
          )
        else
          ...chargers.map(_buildChargerBlock),
      ],
    );
  }

  Widget _buildChargerBlock(EvChargerDetail charger) {
    final powerLabel = charger.powerRating != null
        ? '${charger.type} | ${charger.powerRating! % 1 == 0 ? charger.powerRating!.toInt() : charger.powerRating!.toStringAsFixed(1)} kW'
        : charger.type;
    final tariffText = (charger.priceWithCurrency ?? '').trim();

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
              if (tariffText.isNotEmpty)
                Text(
                  '$tariffText / kWh',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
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

  Widget _buildStationCard(EvChargingStation station) {
    final connectorLabel = station.connectorTypes.isNotEmpty
        ? '${station.connectorTypes.join(' • ')}${station.powerKw != null ? ' (${station.powerKw! % 1 == 0 ? station.powerKw!.toInt() : station.powerKw!.toStringAsFixed(1)} kW)' : ''}'
        : 'Type 2 AC';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: InkWell(
        onTap: () => _showStationDetailSheet(station),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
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
                      ],
                    ),
                    if (station.operatorName.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Builder(
                        builder: (context) {
                          final isFuel = _isFuelStationOperator(station);
                          final badgeBg = isFuel
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFFECFDF5);
                          final badgeFg = isFuel
                              ? const Color(0xFFB45309)
                              : const Color(0xFF047857);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isFuel
                                      ? Icons.local_gas_station_rounded
                                      : Icons.ev_station_rounded,
                                  size: 13,
                                  color: badgeFg,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  station.operatorName,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: badgeFg,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
        ),
      ),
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
