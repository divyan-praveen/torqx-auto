import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../widgets/torqx_brand_header.dart';
import 'filtered_vehicles_screen.dart';

enum _FilterCategory {
  budget,
  bodyType,
  fuelType,
  brands,
  transmission,
  safety,
  comfortStyle,
  techConvenience,
  engineRange,
}

class VehicleFilterScreen extends StatefulWidget {
  final VehicleFilterCriteria initialCriteria;
  final bool returnResultOnApply;

  const VehicleFilterScreen({
    super.key,
    required this.initialCriteria,
    this.returnResultOnApply = false,
  });

  @override
  State<VehicleFilterScreen> createState() => _VehicleFilterScreenState();
}

class _VehicleFilterScreenState extends State<VehicleFilterScreen> {
  static const Color _accentColor = Color(0xFF0038A8);
  static const Color _railBg = Color(0xFFF8FAFC);

  late VehicleFilterCriteria _draft;
  _FilterCategory _activeCategory = _FilterCategory.budget;

  List<CatalogBrand> _brands = const [];
  bool _hasBikeCng = false;
  String _brandSearch = '';
  final TextEditingController _brandSearchController = TextEditingController();

  bool _suvExpanded = true;
  bool _hybridExpanded = true;
  bool _autoExpanded = true;

  int _matchCount = 0;
  bool _counting = true;
  int _countRequestSeq = 0;

  bool get _isBike => _draft.category == 'bike';
  double get _sliderMin => _isBike ? 0.5 : 3.5;
  double get _sliderMax => _isBike ? 25.0 : 100.0;
  int get _sliderDivisions => _isBike ? 245 : 193;

  static const List<({String label, double min, double max})> _carBudgetPresets =
      [
    (label: '₹3.5–7 Lakh', min: 3.5, max: 7.0),
    (label: '₹7–10 Lakh', min: 7.0, max: 10.0),
    (label: '₹10–15 Lakh', min: 10.0, max: 15.0),
    (label: '₹15–20 Lakh', min: 15.0, max: 20.0),
    (label: '₹20–30 Lakh', min: 20.0, max: 30.0),
    (label: '₹30–50 Lakh', min: 30.0, max: 50.0),
    (label: 'Above ₹50 Lakh', min: 50.0, max: 9999.0),
  ];

  static const List<({String label, double min, double max})>
      _bikeBudgetPresets = [
    (label: '₹50K–80K', min: 0.5, max: 0.8),
    (label: '₹80K–₹1.2L', min: 0.8, max: 1.2),
    (label: '₹1.2L–₹2L', min: 1.2, max: 2.0),
    (label: '₹2L–₹4L', min: 2.0, max: 4.0),
    (label: 'Above ₹4L', min: 4.0, max: 9999.0),
  ];

  static const List<String> _suvSubTypes = [
    'Sub-Compact SUV',
    'Compact SUV',
    'Full-Size SUV',
    'SUV Coupe',
  ];

  static const List<String> _carOtherBodyTypes = [
    'Sedan',
    'Hatchback',
    'MUV/MPV',
    'Coupe & Convertible',
    'Pickup',
  ];

  static const List<String> _bikeBodyTypes = [
    'Scooter',
    'Commuter',
    'Sports',
    'Cruiser',
    'Adventure',
  ];

  static const List<String> _hybridSubTypes = [
    'Full/Strong Hybrid',
    'Plug-In Hybrid',
  ];

  static const List<({String key, String title, String subtitle})>
      _automaticSubTypes = [
    (key: 'DCT', title: 'DCT', subtitle: 'Dual Clutch Transmission'),
    (key: 'CVT', title: 'CVT', subtitle: 'Continuously Variable Transmission'),
    (key: 'TC', title: 'TC', subtitle: 'Torque Converter'),
    (key: 'AMT', title: 'AMT', subtitle: 'Automated Manual Transmission'),
  ];

  static const List<String> _carSafetyFeatures = [
    '6 Airbags',
    'ADAS',
    '360° Camera',
    'ABS with EBD',
    'Electronic Stability Control (ESC)',
    'Hill Hold Assist',
    'Tyre Pressure Monitoring (TPMS)',
    'Reverse Camera',
  ];

  static const List<String> _bikeSafetyFeatures = [
    'Dual-Channel ABS',
    'Single-Channel ABS',
    'Traction Control',
    'Disc Brakes',
  ];

  static const List<String> _carComfortFeatures = [
    'Sunroof / Moonroof',
    'Ventilated Seats',
    'Automatic Climate Control',
    'Rear AC Vents',
    'Cruise Control',
    'Alloy Wheels',
    'LED Headlamps',
    'Push Button Start',
  ];

  static const List<String> _bikeComfortFeatures = [
    'LED Headlamps',
    'Alloy Wheels',
    'Cruise Control',
  ];

  static const List<String> _carTechFeatures = [
    'Touchscreen Infotainment',
    'Apple CarPlay / Android Auto',
    'Wireless Charger',
    'Digital Instrument Cluster',
    'Steering-Mounted Controls',
  ];

  static const List<String> _bikeTechFeatures = [
    'TFT / Digital Cluster',
    'Bluetooth & Navigation',
    'USB Charging',
    'Quickshifter',
  ];

  static const List<String> _carEngineBrackets = [
    'Under 1000cc',
    '1000–1500cc',
    '1500–2000cc',
    'Above 2000cc',
  ];

  static const List<String> _bikeEngineBrackets = [
    'Under 125cc',
    '125–200cc',
    '200–400cc',
    'Above 400cc',
  ];

  static const List<String> _evRangeOptions = [
    '300+ km',
    '400+ km',
  ];

  @override
  void initState() {
    super.initState();
    _draft = VehicleFilterCriteria(
      category: widget.initialCriteria.category,
      budgetLabel: widget.initialCriteria.budgetLabel,
      minBudgetLakh: widget.initialCriteria.minBudgetLakh,
      maxBudgetLakh: widget.initialCriteria.maxBudgetLakh,
      bodyTypes: widget.initialCriteria.effectiveBodyTypes,
      fuels: widget.initialCriteria.effectiveFuels,
      transmissions: widget.initialCriteria.effectiveTransmissions,
      brands: Set<String>.from(widget.initialCriteria.brands),
      features: Set<String>.from(widget.initialCriteria.features),
      engineBrackets: Set<String>.from(widget.initialCriteria.engineBrackets),
      evRanges: Set<String>.from(widget.initialCriteria.evRanges),
    );
    _loadMetadata();
    _recomputeMatches();
  }

  @override
  void dispose() {
    _brandSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    final brands =
        await CatalogDbService.instance.getBrands(category: _draft.category);
    final bikeCng = _isBike
        ? await CatalogDbService.instance.hasBikeFuel('CNG')
        : false;
    if (!mounted) return;
    setState(() {
      _brands = brands;
      _hasBikeCng = bikeCng;
    });
  }

  Future<void> _recomputeMatches() async {
    final seq = ++_countRequestSeq;
    setState(() => _counting = true);
    final matches =
        await CatalogDbService.instance.filterVehiclesWithFeatures(_draft);
    if (!mounted || seq != _countRequestSeq) return;
    setState(() {
      _matchCount = matches.length;
      _counting = false;
    });
  }

  void _updateDraft(VehicleFilterCriteria next) {
    setState(() => _draft = next);
    _recomputeMatches();
  }

  void _clearAll() {
    _brandSearchController.clear();
    setState(() {
      _brandSearch = '';
      _draft = VehicleFilterCriteria(category: _draft.category);
    });
    _recomputeMatches();
  }

  void _applyAndProceed() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.returnResultOnApply) {
      Navigator.of(context).pop(_draft);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FilteredVehiclesScreen(initialCriteria: _draft),
      ),
    );
  }

  int _countForCategory(_FilterCategory cat) {
    switch (cat) {
      case _FilterCategory.budget:
        return _draft.hasBudgetFilter ? 1 : 0;
      case _FilterCategory.bodyType:
        return _draft.effectiveBodyTypes.length;
      case _FilterCategory.fuelType:
        return _draft.effectiveFuels.length;
      case _FilterCategory.brands:
        return _draft.brands.length;
      case _FilterCategory.transmission:
        return _draft.effectiveTransmissions.length;
      case _FilterCategory.safety:
        final list = _isBike ? _bikeSafetyFeatures : _carSafetyFeatures;
        return _draft.features.where(list.contains).length;
      case _FilterCategory.comfortStyle:
        final list = _isBike ? _bikeComfortFeatures : _carComfortFeatures;
        return _draft.features.where(list.contains).length;
      case _FilterCategory.techConvenience:
        final list = _isBike ? _bikeTechFeatures : _carTechFeatures;
        return _draft.features.where(list.contains).length;
      case _FilterCategory.engineRange:
        return _draft.engineBrackets.length + _draft.evRanges.length;
    }
  }

  void _toggleSetItem(
    Set<String> current,
    String item,
    VehicleFilterCriteria Function(Set<String> updated) updater,
  ) {
    final next = Set<String>.from(current);
    if (!next.add(item)) {
      next.remove(item);
    }
    _updateDraft(updater(next));
  }

  String _formatLakhShort(double lakh) {
    if (lakh >= _sliderMax && _draft.maxBudgetLakh != null && _draft.maxBudgetLakh! > _sliderMax) {
      return '₹${_sliderMax.toInt()}L+';
    }
    if (lakh < 1.0) {
      final k = (lakh * 100).round();
      return '₹${k}K';
    }
    if (lakh == lakh.roundToDouble()) {
      return '₹${lakh.toInt()} Lakh';
    }
    return '₹${lakh.toStringAsFixed(1)} Lakh';
  }

  @override
  Widget build(BuildContext context) {
    final noun = _isBike
        ? (_matchCount == 1 ? 'Bike' : 'Bikes')
        : (_matchCount == 1 ? 'Car' : 'Cars');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: const TorqXBrandHeader(
        title: 'Filters',
        showBackButton: true,
      ),
      body: Row(
        children: [
          Container(
            width: 132,
            color: _railBg,
            child: ListView(
              padding: const EdgeInsets.only(top: 10, bottom: 20),
              children: [
                _buildRailHeader('BASIC FILTERS'),
                _buildRailItem(_FilterCategory.budget, 'Budget'),
                _buildRailItem(_FilterCategory.bodyType, 'Body Type'),
                _buildRailItem(_FilterCategory.fuelType, 'Fuel Type'),
                _buildRailItem(_FilterCategory.brands, 'Brands'),
                _buildRailItem(_FilterCategory.transmission, 'Transmission'),
                const SizedBox(height: 10),
                _buildRailHeader('FEATURES'),
                _buildRailItem(_FilterCategory.safety, 'Safety'),
                _buildRailItem(_FilterCategory.comfortStyle, 'Comfort & Style'),
                _buildRailItem(
                  _FilterCategory.techConvenience,
                  'Technology & Convenience',
                ),
                const SizedBox(height: 10),
                _buildRailHeader('MORE FILTERS'),
                _buildRailItem(_FilterCategory.engineRange, 'Engine & Range'),
              ],
            ),
          ),
          const VerticalDivider(width: 1, color: Color(0xFFE5E7EB)),
          Expanded(
            child: Container(
              color: Colors.white,
              child: _buildRightPane(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: Row(
            children: [
              TextButton(
                onPressed: _draft.hasAnyFilter ? _clearAll : null,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF374151),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                child: const Text(
                  'Clear All',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: _applyAndProceed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0038A8),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _counting
                        ? 'Counting...'
                        : 'View $_matchCount $noun',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRailHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: Color(0xFF6B7280),
        ),
      ),
    );
  }

  IconData _iconForCategory(_FilterCategory category) {
    switch (category) {
      case _FilterCategory.budget:
        return Icons.currency_rupee_rounded;
      case _FilterCategory.bodyType:
        return _isBike
            ? Icons.two_wheeler_outlined
            : Icons.directions_car_outlined;
      case _FilterCategory.fuelType:
        return Icons.local_gas_station_outlined;
      case _FilterCategory.brands:
        return Icons.sell_outlined;
      case _FilterCategory.transmission:
        return Icons.settings_outlined;
      case _FilterCategory.safety:
        return Icons.shield_outlined;
      case _FilterCategory.comfortStyle:
        return Icons.airline_seat_recline_normal_outlined;
      case _FilterCategory.techConvenience:
        return Icons.touch_app_outlined;
      case _FilterCategory.engineRange:
        return Icons.speed_outlined;
    }
  }

  IconData _iconForFuelType(String fuel) {
    switch (fuel.toLowerCase()) {
      case 'petrol':
        return Icons.local_gas_station_outlined;
      case 'diesel':
        return Icons.oil_barrel_outlined;
      case 'cng':
        return Icons.propane_tank_outlined;
      case 'electric':
        return Icons.electric_bolt_outlined;
      default:
        return Icons.eco_outlined;
    }
  }

  IconData _iconForBodyType(String bodyType) {
    switch (bodyType.toLowerCase()) {
      case 'suv':
      case 'sub-compact suv':
      case 'compact suv':
      case 'full-size suv':
      case 'suv coupe':
        return Icons.directions_car_filled_outlined;
      case 'sedan':
        return Icons.directions_car_outlined;
      case 'hatchback':
        return Icons.time_to_leave_outlined;
      case 'muv/mpv':
        return Icons.airport_shuttle_outlined;
      case 'coupe & convertible':
        return Icons.toys_outlined;
      case 'pickup':
        return Icons.local_shipping_outlined;
      case 'scooter':
        return Icons.electric_scooter_outlined;
      case 'commuter':
        return Icons.two_wheeler_outlined;
      case 'sports':
        return Icons.sports_motorsports_outlined;
      case 'cruiser':
        return Icons.motorcycle_outlined;
      case 'adventure':
        return Icons.terrain_outlined;
      default:
        return _isBike
            ? Icons.two_wheeler_outlined
            : Icons.directions_car_outlined;
    }
  }

  Widget _buildRailItem(_FilterCategory category, String label) {
    final active = _activeCategory == category;
    final count = _countForCategory(category);

    return InkWell(
      onTap: () => setState(() => _activeCategory = category),
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: active ? _accentColor : Colors.transparent,
              width: 3.5,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
        child: Row(
          children: [
            Icon(
              _iconForCategory(category),
              size: 16,
              color: active ? _accentColor : const Color(0xFF6B7280),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.25,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? _accentColor : const Color(0xFF374151),
                ),
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: _accentColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRightPane() {
    switch (_activeCategory) {
      case _FilterCategory.budget:
        return _buildBudgetPane();
      case _FilterCategory.bodyType:
        return _buildBodyTypePane();
      case _FilterCategory.fuelType:
        return _buildFuelTypePane();
      case _FilterCategory.brands:
        return _buildBrandsPane();
      case _FilterCategory.transmission:
        return _buildTransmissionPane();
      case _FilterCategory.safety:
        return _buildFeaturesPane(
          title: 'Safety Features',
          options: _isBike ? _bikeSafetyFeatures : _carSafetyFeatures,
        );
      case _FilterCategory.comfortStyle:
        return _buildFeaturesPane(
          title: 'Comfort & Style',
          options: _isBike ? _bikeComfortFeatures : _carComfortFeatures,
        );
      case _FilterCategory.techConvenience:
        return _buildFeaturesPane(
          title: 'Technology & Convenience',
          options: _isBike ? _bikeTechFeatures : _carTechFeatures,
        );
      case _FilterCategory.engineRange:
        return _buildEngineRangePane();
    }
  }

  Widget _buildPaneTitle(String title, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF6B7280),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetPane() {
    final presets = _isBike ? _bikeBudgetPresets : _carBudgetPresets;
    final rawMin = (_draft.minBudgetLakh ?? _sliderMin).clamp(_sliderMin, _sliderMax);
    final rawMax = (_draft.maxBudgetLakh ?? _sliderMax).clamp(_sliderMin, _sliderMax);
    final sliderValues = RangeValues(
      rawMin <= rawMax ? rawMin : rawMax,
      rawMax >= rawMin ? rawMax : rawMin,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle(
          'Select Budget Range',
          subtitle: 'Ex-showroom price range',
        ),
        Row(
          children: [
            Expanded(
              child: _buildPriceDisplayBox(
                label: 'Min Budget',
                value: _formatLakhShort(sliderValues.start),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '–',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
            Expanded(
              child: _buildPriceDisplayBox(
                label: 'Max Budget',
                value: sliderValues.end >= _sliderMax
                    ? '₹${_sliderMax.toInt()}L+'
                    : _formatLakhShort(sliderValues.end),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        RangeSlider(
          values: sliderValues,
          min: _sliderMin,
          max: _sliderMax,
          divisions: _sliderDivisions,
          activeColor: _accentColor,
          inactiveColor: const Color(0xFFE5E7EB),
          onChanged: (values) {
            final isFullRange =
                values.start <= _sliderMin && values.end >= _sliderMax;
            if (isFullRange) {
              _updateDraft(_draft.copyWith(clearBudget: true));
              return;
            }
            final maxVal = values.end >= _sliderMax ? 9999.0 : values.end;
            final label =
                '${_formatLakhShort(values.start)} – ${values.end >= _sliderMax ? 'Above ₹${_sliderMax.toInt()}L' : _formatLakhShort(values.end)}';
            _updateDraft(
              _draft.copyWith(
                budgetLabel: label,
                minBudgetLakh: values.start,
                maxBudgetLakh: maxVal,
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'QUICK PRESETS',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
            color: Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: presets.map((p) {
            final selected = _draft.budgetLabel == p.label ||
                (_draft.minBudgetLakh == p.min &&
                    _draft.maxBudgetLakh == p.max);
            return ChoiceChip(
              label: Text(p.label),
              selected: selected,
              onSelected: (val) {
                if (!val || selected) {
                  _updateDraft(_draft.copyWith(clearBudget: true));
                } else {
                  _updateDraft(
                    _draft.copyWith(
                      budgetLabel: p.label,
                      minBudgetLakh: p.min,
                      maxBudgetLakh: p.max,
                    ),
                  );
                }
              },
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : const Color(0xFF374151),
              ),
              selectedColor: _accentColor,
              backgroundColor: const Color(0xFFF3F4F6),
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              showCheckmark: false,
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildPriceDisplayBox({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBodyTypePane() {
    final selected = _draft.effectiveBodyTypes;

    if (_isBike) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildPaneTitle('Body Type'),
          ..._bikeBodyTypes.map(
            (bt) => _buildCheckboxRow(
              title: bt,
              leadingIcon: _iconForBodyType(bt),
              checked: selected.contains(bt),
              onTap: () => _toggleSetItem(
                selected,
                bt,
                (next) => _draft.copyWith(bodyStyle: null, bodyTypes: next),
              ),
            ),
          ),
        ],
      );
    }

    final anySuvSelected =
        selected.contains('SUV') || _suvSubTypes.any(selected.contains);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle('Body Type'),
        _buildExpandableParentRow(
          title: 'SUV',
          leadingIcon: _iconForBodyType('SUV'),
          checked: selected.contains('SUV'),
          indeterminate: !selected.contains('SUV') && anySuvSelected,
          expanded: _suvExpanded,
          onToggleCheck: () {
            final next = Set<String>.from(selected);
            if (selected.contains('SUV')) {
              next.remove('SUV');
            } else {
              next.add('SUV');
            }
            _updateDraft(_draft.copyWith(bodyStyle: null, bodyTypes: next));
          },
          onToggleExpand: () => setState(() => _suvExpanded = !_suvExpanded),
        ),
        if (_suvExpanded)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Column(
              children: _suvSubTypes
                  .map(
                    (sub) => _buildCheckboxRow(
                      title: sub,
                      leadingIcon: _iconForBodyType(sub),
                      checked: selected.contains(sub),
                      onTap: () => _toggleSetItem(
                        selected,
                        sub,
                        (next) =>
                            _draft.copyWith(bodyStyle: null, bodyTypes: next),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ..._carOtherBodyTypes.map(
          (bt) => _buildCheckboxRow(
            title: bt,
            leadingIcon: _iconForBodyType(bt),
            checked: selected.contains(bt),
            onTap: () => _toggleSetItem(
              selected,
              bt,
              (next) => _draft.copyWith(bodyStyle: null, bodyTypes: next),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFuelTypePane() {
    final selected = _draft.effectiveFuels;

    if (_isBike) {
      final bikeFuels = <String>['Petrol', 'Electric', if (_hasBikeCng) 'CNG'];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildPaneTitle('Fuel Type'),
          ...bikeFuels.map(
            (f) => _buildCheckboxRow(
              title: f,
              leadingIcon: _iconForFuelType(f),
              checked: selected.contains(f),
              onTap: () => _toggleSetItem(
                selected,
                f,
                (next) => _draft.copyWith(fuel: null, fuels: next),
              ),
            ),
          ),
        ],
      );
    }

    final anyHybrid =
        selected.contains('Hybrid') || _hybridSubTypes.any(selected.contains);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle('Fuel Type'),
        ...['Petrol', 'Diesel', 'CNG', 'Electric'].map(
          (f) => _buildCheckboxRow(
            title: f,
            leadingIcon: _iconForFuelType(f),
            checked: selected.contains(f),
            onTap: () => _toggleSetItem(
              selected,
              f,
              (next) => _draft.copyWith(fuel: null, fuels: next),
            ),
          ),
        ),
        _buildExpandableParentRow(
          title: 'Hybrid',
          leadingIcon: _iconForFuelType('Hybrid'),
          checked: selected.contains('Hybrid'),
          indeterminate: !selected.contains('Hybrid') && anyHybrid,
          expanded: _hybridExpanded,
          onToggleCheck: () {
            final next = Set<String>.from(selected);
            if (selected.contains('Hybrid')) {
              next.remove('Hybrid');
            } else {
              next.add('Hybrid');
            }
            _updateDraft(_draft.copyWith(fuel: null, fuels: next));
          },
          onToggleExpand: () =>
              setState(() => _hybridExpanded = !_hybridExpanded),
        ),
        if (_hybridExpanded)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Column(
              children: _hybridSubTypes
                  .map(
                    (sub) => _buildCheckboxRow(
                      title: sub,
                      leadingIcon: _iconForFuelType(sub),
                      checked: selected.contains(sub),
                      onTap: () => _toggleSetItem(
                        selected,
                        sub,
                        (next) => _draft.copyWith(fuel: null, fuels: next),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildBrandsPane() {
    final q = _brandSearch.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _brands
        : _brands
            .where((b) => b.brand.toLowerCase().contains(q))
            .toList();

    final popular = filtered.take(8).toList();
    final others = filtered.skip(8).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _brandSearchController,
            onChanged: (val) => setState(() => _brandSearch = val),
            decoration: InputDecoration(
              hintText: 'Search Brand',
              hintStyle: const TextStyle(
                fontSize: 13,
                color: Color(0xFF9CA3AF),
              ),
              prefixIcon: const Icon(
                Icons.search,
                size: 19,
                color: Color(0xFF6B7280),
              ),
              suffixIcon: _brandSearch.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _brandSearchController.clear();
                        setState(() => _brandSearch = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFFF3F4F6),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No brands match your search.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    if (popular.isNotEmpty) ...[
                      _buildSubSectionHeader('Popular Brands'),
                      ...popular.map(_buildBrandRow),
                    ],
                    if (others.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _buildSubSectionHeader('Other Brands'),
                      ...others.map(_buildBrandRow),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSubSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: Color(0xFF6B7280),
        ),
      ),
    );
  }

  Widget _buildBrandRow(CatalogBrand brand) {
    final checked = _draft.brands.contains(brand.brand);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _toggleSetItem(
        _draft.brands,
        brand.brand,
        (next) => _draft.copyWith(brands: next),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            _buildCheckboxBox(checked: checked),
            const SizedBox(width: 10),
            Container(
              width: 28,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: brand.logoUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: brand.logoUrl,
                      fit: BoxFit.contain,
                      errorWidget: (_, _, _) => const Icon(
                        Icons.directions_car_outlined,
                        size: 16,
                        color: Colors.grey,
                      ),
                    )
                  : const Icon(
                      Icons.directions_car_outlined,
                      size: 16,
                      color: Colors.grey,
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                brand.brand,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransmissionPane() {
    final selected = _draft.effectiveTransmissions;

    if (_isBike) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildPaneTitle('Transmission'),
          ...['Geared (Manual)', 'Gearless (Automatic)'].map(
            (t) => _buildCheckboxRow(
              title: t,
              checked: selected.contains(t),
              onTap: () => _toggleSetItem(
                selected,
                t,
                (next) => _draft.copyWith(
                  transmission: null,
                  transmissions: next,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final anyAuto = selected.contains('Automatic') ||
        _automaticSubTypes.any((s) => selected.contains(s.key));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle('Transmission'),
        _buildExpandableParentRow(
          title: 'Automatic',
          checked: selected.contains('Automatic'),
          indeterminate: !selected.contains('Automatic') && anyAuto,
          expanded: _autoExpanded,
          onToggleCheck: () {
            final next = Set<String>.from(selected);
            if (selected.contains('Automatic')) {
              next.remove('Automatic');
            } else {
              next.add('Automatic');
            }
            _updateDraft(
              _draft.copyWith(transmission: null, transmissions: next),
            );
          },
          onToggleExpand: () => setState(() => _autoExpanded = !_autoExpanded),
        ),
        if (_autoExpanded)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Column(
              children: _automaticSubTypes
                  .map(
                    (sub) => _buildCheckboxRow(
                      title: sub.title,
                      subtitle: sub.subtitle,
                      checked: selected.contains(sub.key),
                      onTap: () => _toggleSetItem(
                        selected,
                        sub.key,
                        (next) => _draft.copyWith(
                          transmission: null,
                          transmissions: next,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ...['Manual', 'Semi-Automatic'].map(
          (t) => _buildCheckboxRow(
            title: t,
            checked: selected.contains(t),
            onTap: () => _toggleSetItem(
              selected,
              t,
              (next) => _draft.copyWith(
                transmission: null,
                transmissions: next,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFeaturesPane({
    required String title,
    required List<String> options,
  }) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle(title),
        ...options.map(
          (feat) => _buildCheckboxRow(
            title: feat,
            checked: _draft.features.contains(feat),
            onTap: () => _toggleSetItem(
              _draft.features,
              feat,
              (next) => _draft.copyWith(features: next),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEngineRangePane() {
    final brackets = _isBike ? _bikeEngineBrackets : _carEngineBrackets;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPaneTitle('Engine Displacement'),
        ...brackets.map(
          (b) => _buildCheckboxRow(
            title: b,
            checked: _draft.engineBrackets.contains(b),
            onTap: () => _toggleSetItem(
              _draft.engineBrackets,
              b,
              (next) => _draft.copyWith(engineBrackets: next),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _buildPaneTitle('EV Range'),
        ..._evRangeOptions.map(
          (r) => _buildCheckboxRow(
            title: r,
            checked: _draft.evRanges.contains(r),
            onTap: () => _toggleSetItem(
              _draft.evRanges,
              r,
              (next) => _draft.copyWith(evRanges: next),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExpandableParentRow({
    required String title,
    IconData? leadingIcon,
    required bool checked,
    required bool indeterminate,
    required bool expanded,
    required VoidCallback onToggleCheck,
    required VoidCallback onToggleExpand,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onToggleCheck,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    _buildCheckboxBox(
                      checked: checked,
                      indeterminate: indeterminate,
                    ),
                    const SizedBox(width: 10),
                    if (leadingIcon != null) ...[
                      Icon(
                        leadingIcon,
                        size: 18,
                        color: (checked || indeterminate)
                            ? _accentColor
                            : const Color(0xFF6B7280),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight:
                              (checked || indeterminate) ? FontWeight.w700 : FontWeight.w600,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onToggleExpand,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: const Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckboxRow({
    required String title,
    String? subtitle,
    IconData? leadingIcon,
    required bool checked,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildCheckboxBox(checked: checked),
            const SizedBox(width: 10),
            if (leadingIcon != null) ...[
              Icon(
                leadingIcon,
                size: 18,
                color: checked ? _accentColor : const Color(0xFF6B7280),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckboxBox({
    required bool checked,
    bool indeterminate = false,
  }) {
    final active = checked || indeterminate;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: active ? _accentColor : Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: active ? _accentColor : const Color(0xFFD1D5DB),
          width: 1.5,
        ),
      ),
      child: checked
          ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
          : indeterminate
              ? const Icon(Icons.remove_rounded, size: 14, color: Colors.white)
              : null,
    );
  }
}
