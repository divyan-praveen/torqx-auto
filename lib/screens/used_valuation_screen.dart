import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../services/used_valuation_service.dart';

class UsedValuationScreen extends StatefulWidget {
  const UsedValuationScreen({super.key});

  @override
  State<UsedValuationScreen> createState() => _UsedValuationScreenState();
}

class _UsedValuationScreenState extends State<UsedValuationScreen> {
  static const _carFeatures = [
    'Sunroof',
    'ADAS',
    'Touchscreen',
    'Full Service History',
    'New Tyres',
    'Zero-Dep Insurance',
  ];

  static const _bikeFeatures = [
    'Dual-Channel ABS',
    'TFT Cluster',
    'Full Service History',
    'New Tyres',
  ];

  static const _kmPresets = [15000, 35000, 60000, 90000];

  final _exShowroomCtrl = TextEditingController();
  final _kmCtrl = TextEditingController(text: '35000');

  String _category = 'car';
  List<CatalogBrand> _brands = [];
  List<CatalogModel> _models = [];
  List<CatalogVariant> _variants = [];

  CatalogBrand? _selectedBrand;
  CatalogModel? _selectedModel;
  CatalogVariant? _selectedVariant;

  int _mfgYear = 2021;
  int _ownerNumber = 1;
  String _fuelType = 'Petrol';
  final Set<String> _selectedFeatures = {};
  bool _loadingCatalog = true;

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  @override
  void dispose() {
    _exShowroomCtrl.dispose();
    _kmCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBrands() async {
    setState(() => _loadingCatalog = true);
    try {
      final brands = await CatalogDbService.instance.getBrands(category: _category);
      if (!mounted) return;
      setState(() {
        _brands = brands;
        _loadingCatalog = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingCatalog = false);
    }
  }

  Future<void> _onCategoryChanged(String cat) async {
    if (_category == cat) return;
    setState(() {
      _category = cat;
      _selectedBrand = null;
      _selectedModel = null;
      _selectedVariant = null;
      _models = [];
      _variants = [];
      _exShowroomCtrl.clear();
      _selectedFeatures.clear();
      _fuelType = 'Petrol';
    });
    await _loadBrands();
  }

  Future<void> _onBrandSelected(CatalogBrand brand) async {
    setState(() {
      _selectedBrand = brand;
      _selectedModel = null;
      _selectedVariant = null;
      _models = [];
      _variants = [];
      _exShowroomCtrl.clear();
    });
    final models = await CatalogDbService.instance.getModelsByBrand(
      brand.brand,
      category: _category,
    );
    if (!mounted) return;
    setState(() => _models = models);
  }

  Future<void> _onModelSelected(CatalogModel model) async {
    setState(() {
      _selectedModel = model;
      _selectedVariant = null;
      _variants = [];
      if (model.startingPriceLakh > 0) {
        _exShowroomCtrl.text = model.startingPriceLakh.toStringAsFixed(2);
      }
      if (model.fuelTypes.isNotEmpty) {
        _fuelType = _normalizeFuel(model.fuelTypes.first);
      }
    });
    final variants = await CatalogDbService.instance.getVariantsForModel(model.id);
    if (!mounted) return;
    setState(() {
      _variants = variants;
      if (variants.isNotEmpty) {
        final v = variants.first;
        _selectedVariant = v;
        if (v.exShowroomPriceLakh > 0) {
          _exShowroomCtrl.text = v.exShowroomPriceLakh.toStringAsFixed(2);
        }
        if (v.fuelType.trim().isNotEmpty) {
          _fuelType = _normalizeFuel(v.fuelType);
        }
      }
    });
  }

  void _onVariantSelected(CatalogVariant variant) {
    setState(() {
      _selectedVariant = variant;
      if (variant.exShowroomPriceLakh > 0) {
        _exShowroomCtrl.text = variant.exShowroomPriceLakh.toStringAsFixed(2);
      }
      if (variant.fuelType.trim().isNotEmpty) {
        _fuelType = _normalizeFuel(variant.fuelType);
      }
    });
  }

  String _normalizeFuel(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('diesel')) return 'Diesel';
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('electric') || lower == 'ev') return 'Electric';
    if (lower.contains('hybrid')) return 'Hybrid';
    return 'Petrol';
  }

  double get _exShowroomLakh =>
      double.tryParse(_exShowroomCtrl.text.trim().replaceAll(',', '')) ?? 0.0;

  int get _kmDriven =>
      int.tryParse(_kmCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  UsedValuationResult get _valuation => UsedValuationService.calculate(
        category: _category,
        exShowroomLakh: _exShowroomLakh,
        mfgYear: _mfgYear,
        kmDriven: _kmDriven,
        ownerNumber: _ownerNumber,
        fuelType: _fuelType,
        selectedFeatures: _selectedFeatures.toList(),
      );

  Future<void> _openSearchSheet<T>({
    required String title,
    required List<T> items,
    required String Function(T) labelOf,
    String Function(T)? subtitleOf,
    required ValueChanged<T> onSelected,
  }) async {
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
          builder: (ctx, setSheetState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final filtered = q.isEmpty
                ? items
                : items
                    .where((e) => labelOf(e).toLowerCase().contains(q))
                    .toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.65,
              maxChildSize: 0.9,
              minChildSize: 0.4,
              builder: (_, scrollCtrl) => Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching options found',
                              style: TextStyle(color: Color(0xFF6B7280)),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, indent: 16, endIndent: 16),
                            itemBuilder: (_, i) {
                              final item = filtered[i];
                              final sub = subtitleOf?.call(item);
                              return ListTile(
                                title: Text(
                                  labelOf(item),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14.5,
                                  ),
                                ),
                                subtitle: sub != null && sub.isNotEmpty
                                    ? Text(
                                        sub,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF6B7280),
                                        ),
                                      )
                                    : null,
                                onTap: () {
                                  Navigator.of(sheetCtx).pop();
                                  onSelected(item);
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
  }

  @override
  Widget build(BuildContext context) {
    final result = _valuation;
    final hasPrice = result.originalExShowroomLakh > 0;
    final featurePool = _category == 'bike' ? _bikeFeatures : _carFeatures;
    final fuelOptions = _category == 'bike'
        ? const ['Petrol', 'Electric']
        : const ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'];
    final years = List.generate(32, (i) => 2026 - i); // 2026 down to 1995

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0038A8),
        title: const Text('Used Vehicle Valuation'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          // Live Result Showcase Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0038A8), Color(0xFF0A235C)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0038A8).withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'ESTIMATED FAIR MARKET VALUE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (hasPrice)
                      Text(
                        '-${result.depreciationPct.toStringAsFixed(0)}% dep.',
                        style: const TextStyle(
                          color: Color(0xFFBFDBFE),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!hasPrice)
                  const Text(
                    'Select a vehicle or enter Ex-Showroom price below to calculate fair market value.',
                    style: TextStyle(
                      color: Color(0xFFDBEAFE),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  )
                else ...[
                  Text(
                    'Rs. ${result.minPriceLakh.toStringAsFixed(2)} Lakh – Rs. ${result.maxPriceLakh.toStringAsFixed(2)} Lakh',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Recommended Asking Price',
                          style: TextStyle(
                            color: Color(0xFF374151),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Rs. ${result.fairPriceLakh.toStringAsFixed(2)} Lakh',
                          style: const TextStyle(
                            color: Color(0xFF0038A8),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _ImpactStat(
                        label: 'Ex-Showroom',
                        value: 'Rs. ${result.originalExShowroomLakh.toStringAsFixed(2)}L',
                      ),
                      _ImpactStat(
                        label: 'KM Impact',
                        value: _pctString(result.kmAdjustment),
                      ),
                      _ImpactStat(
                        label: 'Owner Impact',
                        value: _pctString(result.ownerAdjustment),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    result.summaryNote,
                    style: const TextStyle(
                      color: Color(0xFFBFDBFE),
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Card 1 — Vehicle Selection
          _SectionCard(
            title: 'VEHICLE SELECTION',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Car / Bike Segmented Toggle
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      _SegmentPill(
                        label: 'Car',
                        icon: Icons.directions_car_filled_rounded,
                        selected: _category == 'car',
                        onTap: () => _onCategoryChanged('car'),
                      ),
                      _SegmentPill(
                        label: 'Bike',
                        icon: Icons.two_wheeler_rounded,
                        selected: _category == 'bike',
                        onTap: () => _onCategoryChanged('bike'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _SelectorTile(
                        label: 'Brand',
                        value: _selectedBrand?.brand ??
                            (_loadingCatalog ? 'Loading...' : 'Select Brand'),
                        hasValue: _selectedBrand != null,
                        onTap: _brands.isEmpty
                            ? null
                            : () => _openSearchSheet<CatalogBrand>(
                                  title: 'Select Brand',
                                  items: _brands,
                                  labelOf: (b) => b.brand,
                                  subtitleOf: (b) => '${b.modelCount} models',
                                  onSelected: _onBrandSelected,
                                ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SelectorTile(
                        label: 'Model',
                        value: _selectedModel?.modelName ?? 'Select Model',
                        hasValue: _selectedModel != null,
                        onTap: _models.isEmpty
                            ? null
                            : () => _openSearchSheet<CatalogModel>(
                                  title: 'Select Model',
                                  items: _models,
                                  labelOf: (m) => m.modelName,
                                  subtitleOf: (m) =>
                                      'From Rs. ${m.startingPriceLakh.toStringAsFixed(2)} Lakh',
                                  onSelected: _onModelSelected,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _SelectorTile(
                        label: 'Variant',
                        value: _selectedVariant != null
                            ? '${_selectedVariant!.variantName} (Rs. ${_selectedVariant!.exShowroomPriceLakh.toStringAsFixed(2)}L)'
                            : (_variants.isEmpty ? 'Select Model First' : 'Select Variant'),
                        hasValue: _selectedVariant != null,
                        onTap: _variants.isEmpty
                            ? null
                            : () => _openSearchSheet<CatalogVariant>(
                                  title: 'Select Variant',
                                  items: _variants,
                                  labelOf: (v) => v.variantName,
                                  subtitleOf: (v) =>
                                      'Rs. ${v.exShowroomPriceLakh.toStringAsFixed(2)} Lakh • ${v.fuelType} • ${v.transmission}',
                                  onSelected: _onVariantSelected,
                                ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: _SelectorTile(
                        label: 'Mfg Year',
                        value: '$_mfgYear',
                        hasValue: true,
                        onTap: () => _openSearchSheet<int>(
                          title: 'Select Mfg Year',
                          items: years,
                          labelOf: (y) => '$y',
                          onSelected: (y) => setState(() => _mfgYear = y),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _exShowroomCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Ex-Showroom Price (Rs. Lakh)',
                    hintText: 'e.g. 10.50',
                    suffixText: 'Lakh',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Card 2 — Usage, Ownership & Highlights
          _SectionCard(
            title: 'USAGE, OWNERSHIP & HIGHLIGHTS',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _kmCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'KM Driven',
                    hintText: 'e.g. 42000',
                    suffixText: 'km',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _kmPresets.map((km) {
                    final active = _kmDriven == km;
                    final label = '${(km / 1000).round()},000 km';
                    return ChoiceChip(
                      label: Text(label, style: const TextStyle(fontSize: 12)),
                      selected: active,
                      selectedColor: const Color(0xFFEEF2FF),
                      backgroundColor: const Color(0xFFF8FAFC),
                      labelStyle: TextStyle(
                        color: active ? const Color(0xFF0038A8) : const Color(0xFF374151),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: active ? const Color(0xFF0038A8) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      onSelected: (_) => setState(() {
                        _kmCtrl.text = '$km';
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Ownership',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final entry in const [
                      (1, '1st'),
                      (2, '2nd'),
                      (3, '3rd'),
                      (4, '4th+'),
                    ]) ...[
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: entry.$1 == 4 ? 0 : 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _ownerNumber = entry.$1),
                            child: Container(
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _ownerNumber == entry.$1
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _ownerNumber == entry.$1
                                      ? const Color(0xFF0038A8)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Text(
                                entry.$2,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: _ownerNumber == entry.$1
                                      ? Colors.white
                                      : const Color(0xFF374151),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Fuel Type',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: fuelOptions.map((fuel) {
                    final active = _fuelType == fuel;
                    return ChoiceChip(
                      label: Text(fuel, style: const TextStyle(fontSize: 12)),
                      selected: active,
                      selectedColor: const Color(0xFFEEF2FF),
                      backgroundColor: const Color(0xFFF8FAFC),
                      labelStyle: TextStyle(
                        color: active ? const Color(0xFF0038A8) : const Color(0xFF374151),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: active ? const Color(0xFF0038A8) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      onSelected: (_) => setState(() => _fuelType = fuel),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Highlights (Optional)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: featurePool.map((feat) {
                    final selected = _selectedFeatures.contains(feat);
                    return FilterChip(
                      label: Text(feat, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      checkmarkColor: const Color(0xFF0038A8),
                      selectedColor: const Color(0xFFEEF2FF),
                      backgroundColor: const Color(0xFFF8FAFC),
                      labelStyle: TextStyle(
                        color: selected ? const Color(0xFF0038A8) : const Color(0xFF374151),
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: selected ? const Color(0xFF0038A8) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      onSelected: (val) => setState(() {
                        if (val) {
                          _selectedFeatures.add(feat);
                        } else {
                          _selectedFeatures.remove(feat);
                        }
                      }),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _pctString(double val) {
    final pct = (val * 100).round();
    if (pct == 0) return '0%';
    return pct > 0 ? '+$pct%' : '$pct%';
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0038A8) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : const Color(0xFF475569),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectorTile extends StatelessWidget {
  final String label;
  final String value;
  final bool hasValue;
  final VoidCallback? onTap;

  const _SelectorTile({
    required this.label,
    required this.value,
    required this.hasValue,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: onTap == null ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: hasValue ? FontWeight.w700 : FontWeight.w500,
                      color: hasValue
                          ? const Color(0xFF111827)
                          : const Color(0xFF9CA3AF),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImpactStat extends StatelessWidget {
  final String label;
  final String value;

  const _ImpactStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF93C5FD),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
