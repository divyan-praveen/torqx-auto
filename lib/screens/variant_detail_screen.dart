import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../services/on_road_price_service.dart';
import '../utils/price_formatter.dart';

class VariantDetailScreen extends StatefulWidget {
  final CatalogModel model;
  final CatalogVariant variant;

  const VariantDetailScreen({
    super.key,
    required this.model,
    required this.variant,
  });

  @override
  State<VariantDetailScreen> createState() => _VariantDetailScreenState();
}

class _VariantDetailScreenState extends State<VariantDetailScreen> {
  late CatalogVariant _variant;
  String _selectedStateCode = OnRoadPriceService.instance.cachedStateCode;

  @override
  void initState() {
    super.initState();
    _variant = widget.variant;
    _loadStateCode();
    _loadVariantById();
  }

  Future<void> _loadStateCode() async {
    final code = await OnRoadPriceService.instance.detectUserStateOnce();
    if (!mounted) return;
    setState(() => _selectedStateCode = code);
  }

  int _countSpecKeys(CatalogVariant v) {
    int count = 0;
    for (final section in v.specifications.values) {
      if (section is Map) {
        count += section.length;
      }
    }
    return count > 0 ? count : v.fullSpecifications.length;
  }

  Future<void> _loadVariantById() async {
    final fresh = await CatalogDbService.instance.getVariantById(widget.variant.id);
    if (!mounted) return;
    if (fresh != null) {
      setState(() {
        _variant = fresh;
      });
    }

    final current = fresh ?? _variant;
    final needsRemote = _countSpecKeys(current) <= 9 ||
        (current.includedFeatures.isEmpty && current.missingFeatures.isEmpty);
    if (needsRemote) {
      final detail = await CatalogDbService.instance
          .fetchAndCacheModelDetail(widget.model.slug);
      if (!mounted || detail == null) return;
      CatalogVariant? matched;
      for (final item in detail.variants) {
        if (item.id == current.id ||
            item.variantName.toLowerCase() ==
                current.variantName.toLowerCase()) {
          matched = item;
          break;
        }
      }
      if (matched != null) {
        setState(() {
          _variant = matched!;
        });
      }
    }
  }

  Map<String, List<String>> _groupFeatures(List<Map<String, String>> items) {
    final grouped = <String, List<String>>{};
    for (final item in items) {
      final cat = item['category'] ?? 'Features';
      final name = item['name'] ?? '';
      final val = (item['value'] ?? '').trim();
      if (name.isEmpty) continue;
      final display = (val.isNotEmpty && val.toLowerCase() != 'yes' && val.toLowerCase() != 'true')
          ? '$name: $val'
          : name;
      grouped.putIfAbsent(cat, () => []).add(display);
    }
    return grouped;
  }

  List<_HighlightItem> _extractVariantHighlights(List<Map<String, String>> included) {
    final rules = <({String label, IconData icon, bool Function(String n, String v) match})>[
      (
        label: 'Sunroof',
        icon: Icons.wb_sunny_outlined,
        match: (n, v) => n.contains('sunroof'),
      ),
      (
        label: 'Touchscreen',
        icon: Icons.touch_app_outlined,
        match: (n, v) =>
            n.contains('touchscreen') ||
            (n.contains('infotainment') && v.contains('touch')) ||
            (n.contains('display') && !n.contains('instrument')),
      ),
      (
        label: 'Cruise Control',
        icon: Icons.speed_outlined,
        match: (n, v) => n.contains('cruise control'),
      ),
      (
        label: 'Alloy Wheels',
        icon: Icons.tire_repair_outlined,
        match: (n, v) =>
            n.contains('alloy') || (n.contains('wheel') && v.contains('alloy')),
      ),
      (
        label: 'Auto Climate',
        icon: Icons.ac_unit_outlined,
        match: (n, v) =>
            n.contains('climate control') ||
            (n.contains('air conditioner') && v.contains('automatic')),
      ),
      (
        label: '360° Camera',
        icon: Icons.cameraswitch_outlined,
        match: (n, v) =>
            (n.contains('parking assist') && v.contains('360')) ||
            v.contains('360 degree'),
      ),
      (
        label: 'Wireless Charger',
        icon: Icons.battery_charging_full_outlined,
        match: (n, v) => n.contains('wireless charger'),
      ),
      (
        label: 'Push Start',
        icon: Icons.power_settings_new_outlined,
        match: (n, v) => n.contains('button start') || n.contains('keyless start'),
      ),
      (
        label: 'LED Headlamps',
        icon: Icons.light_mode_outlined,
        match: (n, v) =>
            (n.contains('headlamp') || n.contains('headlight')) && v.contains('led'),
      ),
    ];

    final found = <_HighlightItem>[];
    for (final rule in rules) {
      final hit = included.any((item) {
        final n = (item['name'] ?? '').toLowerCase();
        final v = (item['value'] ?? '').toLowerCase();
        return rule.match(n, v);
      });
      if (hit) {
        found.add(_HighlightItem(icon: rule.icon, label: rule.label));
      }
      if (found.length >= 6) break;
    }
    return found;
  }

  Future<String?> _pickStateCodeSheet() async {
    String searchQuery = '';
    bool detectingGps = false;

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            final query = searchQuery.trim().toLowerCase();
            final rules = OnRoadPriceService.instance.allRules
                .where(
                  (r) =>
                      query.isEmpty ||
                      r.stateName.toLowerCase().contains(query) ||
                      r.stateCode.toLowerCase().contains(query),
                )
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              expand: false,
              builder: (_, scrollCtrl) {
                return SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Select State / UT',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 20),
                              onPressed: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                Navigator.of(sheetContext).pop();
                              },
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: detectingGps
                              ? null
                              : () async {
                                  setModalState(() => detectingGps = true);
                                  final code = await OnRoadPriceService.instance
                                      .detectStateWithGps(saveResult: false);
                                  if (sheetContext.mounted) {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    Navigator.of(sheetContext).pop(code);
                                  }
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFA7F3D0),
                              ),
                            ),
                            child: Row(
                              children: [
                                if (detectingGps)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF059669),
                                    ),
                                  )
                                else
                                  const Icon(
                                    Icons.my_location_rounded,
                                    size: 18,
                                    color: Color(0xFF059669),
                                  ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'Use Current GPS Location',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF065F46),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: TextField(
                          onChanged: (val) =>
                              setModalState(() => searchQuery = val),
                          decoration: InputDecoration(
                            hintText: 'Search 28 States & 8 UTs...',
                            hintStyle: const TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF9CA3AF),
                            ),
                            prefixIcon: const Icon(
                              Icons.search,
                              size: 20,
                              color: Color(0xFF6B7280),
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF3F4F6),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.separated(
                          controller: scrollCtrl,
                          itemCount: rules.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            color: Color(0xFFF3F4F6),
                          ),
                          itemBuilder: (_, idx) {
                            final r = rules[idx];
                            final selected = r.stateCode == _selectedStateCode;
                            return ListTile(
                              dense: true,
                              onTap: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                Navigator.of(sheetContext).pop(r.stateCode);
                              },
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      r.stateName,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: const Color(0xFF111827),
                                      ),
                                    ),
                                  ),
                                  if (r.isUt) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF3F4F6),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'UT',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF4B5563),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: Color(0xFF059669),
                                      size: 20,
                                    )
                                  : Text(
                                      r.stateCode,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF9CA3AF),
                                      ),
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
      },
    );
  }

  void _showOnRoadBreakupSheet(CatalogVariant v) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            final breakdown = OnRoadPriceService.instance.calculateBreakdown(
              exShowroomLakh: v.exShowroomPriceLakh,
              stateCode: _selectedStateCode,
              vehicleCategory: widget.model.vehicleCategory,
              fuelType: v.fuelType,
              engineCc: v.engineCc,
            );
            final rtoNote = breakdown.rtoRoadTaxRupees == 0
                ? 'EV Exempt'
                : '${breakdown.effectiveRtoPct % 1 == 0 ? breakdown.effectiveRtoPct.toStringAsFixed(0) : breakdown.effectiveRtoPct.toStringAsFixed(2)}%';

            Widget breakupRow(String label, String val) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF4B5563),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      val,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF111827),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                );

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.88,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5E7EB),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'On-Road Price Breakup',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.model.displayTitle} • ${v.variantName}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF6B7280),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => Navigator.of(sheetContext).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () async {
                          final picked = await _pickStateCodeSheet();
                          if (picked != null && mounted) {
                            await OnRoadPriceService.instance
                                .saveSelectedStateCode(
                              picked,
                              autoDetected: false,
                            );
                            if (!mounted) return;
                            setState(() => _selectedStateCode = picked);
                            if (sheetContext.mounted) {
                              setModalState(() {});
                            }
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFE5E7EB),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                size: 15,
                                color: Color(0xFF374151),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  breakdown.stateName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF374151),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: Color(0xFF4B5563),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      breakupRow(
                        'Ex-Showroom Price',
                        '${OnRoadPriceService.formatRupees(breakdown.exShowroomRupees)} (${PriceFormatter.formatLakh(breakdown.exShowroomLakh, shortLakh: true)})',
                      ),
                      const Divider(height: 18, color: Color(0xFFF1F5F9)),
                      breakupRow(
                        'RTO & Road Tax (${breakdown.stateCode} • $rtoNote)',
                        OnRoadPriceService.formatRupees(
                          breakdown.rtoRoadTaxRupees,
                        ),
                      ),
                      const Divider(height: 18, color: Color(0xFFF1F5F9)),
                      breakupRow(
                        'Comprehensive Insurance (TP + OD)',
                        OnRoadPriceService.formatRupees(
                          breakdown.insuranceRupees,
                        ),
                      ),
                      if (breakdown.tcsRupees > 0) ...[
                        const Divider(height: 18, color: Color(0xFFF1F5F9)),
                        breakupRow(
                          'TCS (1% above Rs. 10 Lakh)',
                          OnRoadPriceService.formatRupees(breakdown.tcsRupees),
                        ),
                      ],
                      const Divider(height: 18, color: Color(0xFFF1F5F9)),
                      breakupRow(
                        'Registration, Smart Card, HSRP & FASTag',
                        OnRoadPriceService.formatRupees(
                          breakdown.regFastagRupees,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Flexible(
                              child: Text(
                                'Total Est. On-Road Price',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF065F46),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  PriceFormatter.formatLakh(
                                    breakdown.totalOnRoadLakh,
                                  ),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF059669),
                                  ),
                                ),
                                Text(
                                  OnRoadPriceService.formatRupees(
                                    breakdown.totalOnRoadRupees,
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF047857),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '*Indicative state-wise on-road estimate; actual dealer insurance & accessories may vary.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7280),
                          height: 1.35,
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

  @override
  Widget build(BuildContext context) {
    final v = _variant;
    final theme = Theme.of(context);
    final included = v.includedFeatures;
    final missing = v.missingFeatures;
    final highlights = _extractVariantHighlights(included);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          widget.model.displayTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v.variantName,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      PriceFormatter.formatLakh(v.exShowroomPriceLakh),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: widget.model.isDiscontinued
                            ? const Color(0xFF374151)
                            : theme.colorScheme.primary,
                      ),
                    ),
                    if (widget.model.isDiscontinued)
                      const Text(
                        'Last recorded ex-showroom',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else if (v.exShowroomPriceLakh > 0) ...[
                      Builder(
                        builder: (context) {
                          final breakdown =
                              OnRoadPriceService.instance.calculateBreakdown(
                            exShowroomLakh: v.exShowroomPriceLakh,
                            stateCode: _selectedStateCode,
                            vehicleCategory: widget.model.vehicleCategory,
                            fuelType: v.fuelType,
                            engineCc: v.engineCc,
                          );
                          return GestureDetector(
                            onTap: () => _showOnRoadBreakupSheet(v),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Est. On-Road • ${breakdown.stateCode}: ${PriceFormatter.formatLakh(breakdown.totalOnRoadLakh)} ▾',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF059669),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _MetaChip(icon: Icons.local_gas_station, label: v.fuelType),
                    _MetaChip(icon: Icons.settings, label: v.transmission),
                    if (v.mileageDisplay != null && v.mileageDisplay!.isNotEmpty)
                      _MetaChip(icon: Icons.speed, label: v.mileageDisplay!),
                  ],
                ),
                if (highlights.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Variant Highlights',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade600,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: highlights
                          .map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: const Color(0xFFA7F3D0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      h.icon,
                                      size: 13,
                                      color: const Color(0xFF047857),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      h.label,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF065F46),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _buildBodyTabs(v, included, missing),
        ],
      ),
    );
  }

  Widget _buildBodyTabs(
    CatalogVariant v,
    List<Map<String, String>> included,
    List<Map<String, String>> missing,
  ) {
    final hasAnySpecs =
        v.specifications.isNotEmpty || v.fullSpecifications.isNotEmpty;
    final dynamicTabs = <({String title, Widget view})>[
      if (included.isNotEmpty)
        (
          title: 'Included (${included.length})',
          view: _buildFeatureList(included, isIncluded: true),
        ),
      if (missing.isNotEmpty)
        (
          title: 'Not Included (${missing.length})',
          view: _buildFeatureList(missing, isIncluded: false),
        ),
      if (hasAnySpecs)
        (
          title: 'Full Specs',
          view: _buildFullSpecsTab(v),
        ),
    ];

    if (dynamicTabs.isEmpty) {
      return Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline, size: 42, color: Colors.grey.shade400),
                const SizedBox(height: 12),
                Text(
                  'Detailed specifications are not available for this variant',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Expanded(
      child: DefaultTabController(
        length: dynamicTabs.length,
        child: Column(
          children: [
            Container(
              color: Colors.white,
              child: TabBar(
                labelColor: const Color(0xFF0F172A),
                unselectedLabelColor: Colors.grey.shade600,
                indicatorColor: const Color(0xFFE11D48),
                indicatorWeight: 3,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                labelStyle: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 12.5),
                unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.w600, fontSize: 12.5),
                tabs: dynamicTabs
                    .map(
                      (t) => Tab(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(t.title),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: dynamicTabs.map((t) => t.view).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureList(
    List<Map<String, String>> items, {
    required bool isIncluded,
  }) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            isIncluded
                ? 'Feature checklist is not available for this variant yet.'
                : 'No missing features recorded for this variant.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
      );
    }

    final grouped = _groupFeatures(items);
    final categories = grouped.keys.toList();

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: categories.length,
      itemBuilder: (context, idx) {
        final cat = categories[idx];
        final list = grouped[cat]!;
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                ...list.map(
                  (feat) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isIncluded
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 18,
                          color: isIncluded
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFE11D48).withValues(alpha: 0.78),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            feat,
                            style: TextStyle(
                              fontSize: 13,
                              color: isIncluded
                                  ? const Color(0xFF1E293B)
                                  : Colors.grey.shade700,
                              fontWeight:
                                  isIncluded ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullSpecsTab(CatalogVariant v) {
    final specs = <String, Map<String, dynamic>>{};
    for (final entry in v.specifications.entries) {
      if (entry.value is Map) {
        specs[entry.key] = Map<String, dynamic>.from(entry.value as Map);
      }
    }
    if (specs.isEmpty && v.fullSpecifications.isNotEmpty) {
      specs['Key Specifications'] = v.fullSpecifications;
    }

    if (specs.isEmpty) {
      return const Center(child: Text('No detailed specifications available.'));
    }

    final categories = specs.keys.toList();
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: categories.length,
      itemBuilder: (context, idx) {
        final cat = categories[idx];
        final rows = specs[cat]!.entries.toList();
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF0038A8),
                  ),
                ),
                const SizedBox(height: 8),
                ...rows.map(
                  (e) => Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Colors.grey.shade100),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(
                            e.key,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 6,
                          child: Text(
                            e.value.toString(),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HighlightItem {
  final IconData icon;
  final String label;

  const _HighlightItem({required this.icon, required this.label});
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF0038A8)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
