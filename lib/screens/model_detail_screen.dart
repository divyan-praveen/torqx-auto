import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import '../config/api_config.dart';
import '../models/catalog_models.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/on_road_price_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/animated_submit_button.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'brand_explorer_screen.dart';
import 'compare_screen.dart';
import 'variant_detail_screen.dart';
import 'vehicle_360_screen.dart';
import 'vehicle_gallery_screen.dart';

class ModelDetailScreen extends StatefulWidget {
  final String slug;
  final CatalogModel? initialModel;
  final int? initialVariantId;
  final String? initialVariantName;

  const ModelDetailScreen({
    super.key,
    required this.slug,
    this.initialModel,
    this.initialVariantId,
    this.initialVariantName,
  });

  @override
  State<ModelDetailScreen> createState() => _ModelDetailScreenState();
}

class _ModelDetailScreenState extends State<ModelDetailScreen> {
  static const bool _show360Feature = false;

  CatalogModelDetail? _detail;
  bool _loading = true;
  String? _brandLogoUrl;
  List<CatalogModel> _relatedVehicles = const [];

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _variantsSectionKey = GlobalKey();
  final GlobalKey _emiSectionKey = GlobalKey();
  final GlobalKey _breakupSectionKey = GlobalKey();
  final PageController _heroPageController = PageController();
  int _heroPageIndex = 0;
  int _selectedVariantIndex = 0;
  String? _selectedVariantFuelFilter;
  String? _selectedVariantTransmissionFilter;
  String _variantsSectionFuelFilter = 'All';
  String _variantsSectionTransmissionFilter = 'All';
  bool _showAllVariants = false;
  String _selectedStateCode = 'KA';
  bool _isOnRoadExpanded = false;
  bool _isEmiExpanded = false;
  bool _isBreakupExpanded = false;
  double _downPaymentPct = 20;
  double _interestRate = 9.2;
  int _tenureMonths = 60;
  int _selectedSnapshotYears = 5;
  bool _showColourStrip = false;
  int? _selectedColorIndex;

  @override
  void initState() {
    super.initState();
    _selectedVariantFuelFilter = null;
    _selectedVariantTransmissionFilter = null;
    _variantsSectionFuelFilter = 'All';
    _variantsSectionTransmissionFilter = 'All';
    _showAllVariants = false;
    _initStateAndRules();
    _load();
  }

  Future<void> _initStateAndRules() async {
    final detected = await OnRoadPriceService.instance.detectUserStateOnce();
    if (!mounted) return;
    setState(() => _selectedStateCode = detected);
  }

  @override
  void didUpdateWidget(covariant ModelDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug) {
      _selectedVariantFuelFilter = null;
      _selectedVariantTransmissionFilter = null;
      _variantsSectionFuelFilter = 'All';
      _variantsSectionTransmissionFilter = 'All';
      _showAllVariants = false;
      _selectedVariantIndex = 0;
      _isOnRoadExpanded = false;
      _relatedVehicles = const [];
      _load();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _heroPageController.dispose();
    super.dispose();
  }

  int _resolveInitialVariantIndex(List<CatalogVariant> variants) {
    if (variants.isEmpty) return 0;
    if (widget.initialVariantId != null) {
      final byId = variants.indexWhere((v) => v.id == widget.initialVariantId);
      if (byId >= 0) return byId;
    }
    final targetName = widget.initialVariantName?.trim().toLowerCase();
    if (targetName != null && targetName.isNotEmpty) {
      final byName = variants.indexWhere(
        (v) => v.variantName.trim().toLowerCase() == targetName,
      );
      if (byName >= 0) return byName;
    }
    if (_selectedVariantIndex >= 0 && _selectedVariantIndex < variants.length) {
      return _selectedVariantIndex;
    }
    return 0;
  }

  Future<void> _load() async {
    final detail = await CatalogDbService.instance.getModelDetail(widget.slug);
    final m = detail?.model ?? widget.initialModel;
    String? logo;
    List<CatalogModel> related = const [];
    if (m != null) {
      CatalogDbService.instance.recordRecentVehicle(m);
      logo = await CatalogDbService.instance
          .getBrandLogoUrl(m.brand, m.vehicleCategory);
      related = await CatalogDbService.instance.getRelatedVehicles(m);
    }
    if (!mounted) return;
    final initialIdx = detail != null
        ? _resolveInitialVariantIndex(detail.variants)
        : _selectedVariantIndex;
    setState(() {
      _detail = detail;
      _brandLogoUrl = logo;
      _relatedVehicles = related;
      _selectedVariantIndex = initialIdx;
      _loading = false;
    });

    final missingMedia = m == null ||
        m.galleryImages.isEmpty ||
        m.colorOptions.any(
          (c) => ((c['image_url'] ?? c['imageUrl'] ?? '').toString().trim())
              .isEmpty,
        );
    if (missingMedia) {
      final fresh =
          await CatalogDbService.instance.fetchAndCacheModelDetail(widget.slug);
      if (!mounted || fresh == null) return;
      final urlsToEvict = <String>{
        if (m != null && m.cardImageUrl.trim().isNotEmpty)
          m.cardImageUrl.trim(),
        if (fresh.model.cardImageUrl.trim().isNotEmpty)
          fresh.model.cardImageUrl.trim(),
        ...fresh.model.galleryImages
            .map((g) => (g['url'] ?? '').toString().trim())
            .where((u) => u.isNotEmpty),
        ...fresh.model.colorOptions
            .map((c) => (c['image_url'] ?? c['imageUrl'] ?? '').toString().trim())
            .where((u) => u.isNotEmpty),
      };
      for (final u in urlsToEvict) {
        CachedNetworkImage.evictFromCache(u);
      }
      CatalogDbService.instance.recordRecentVehicle(fresh.model);
      final freshRelated = _relatedVehicles.isEmpty
          ? await CatalogDbService.instance.getRelatedVehicles(fresh.model)
          : _relatedVehicles;
      if (!mounted) return;
      final freshIdx = _resolveInitialVariantIndex(fresh.variants);
      setState(() {
        _detail = fresh;
        _relatedVehicles = freshRelated;
        _selectedVariantIndex = freshIdx;
      });
    }
  }

  List<String> _heroImages(CatalogModel model) {
    final galleryUrls = model.galleryImages
        .map((g) => (g['url'] ?? '').toString().trim())
        .where((u) => u.isNotEmpty)
        .toList();
    if (galleryUrls.isEmpty) {
      return [model.cardImageUrl];
    }
    return galleryUrls;
  }

  String _activeHeroLabel(CatalogModel model) {
    if (_selectedColorIndex != null &&
        _selectedColorIndex! >= 0 &&
        _selectedColorIndex! < model.colorOptions.length) {
      final selectedColor = model.colorOptions[_selectedColorIndex!];
      final colorUrl =
          ((selectedColor['image_url'] ?? selectedColor['imageUrl'] ?? '')
                  .toString())
              .trim();
      if (colorUrl.isNotEmpty) {
        return (selectedColor['name'] ?? '').toString().trim();
      }
    }
    final items = model.galleryImages
        .where((g) => (g['url'] ?? '').toString().trim().isNotEmpty)
        .toList();
    if (items.isEmpty) return '';
    final idx = _heroPageIndex.clamp(0, items.length - 1);
    return (items[idx]['label'] ?? '').toString().trim();
  }

  Color _parseHex(String raw) {
    final cleaned = raw.split(',').first.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return Colors.grey.shade400;
  }

  void _scrollToSection(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 220), () {
        final ctx = key.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5, // centers the expanded panel cleanly on screen
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      });
    });
  }

  Widget _buildInlineBreakupPanel(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    final breakdown = _computeOnRoadBreakdown(model, selectedVariant);
    if (model.isDiscontinued || breakdown.totalOnRoadLakh <= 0) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${selectedVariant?.variantName ?? model.modelName} • ${breakdown.stateName}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0038A8),
              ),
            ),
            const SizedBox(height: 10),
            _buildBreakdownLine(
              'Ex-Showroom Price',
              _formatRupees(breakdown.exShowroomRupees),
            ),
            _buildBreakdownLine(
              'RTO & Road Tax (${breakdown.stateCode})',
              _formatRupees(breakdown.rtoRoadTaxRupees),
            ),
            _buildBreakdownLine(
              'Comprehensive Insurance',
              _formatRupees(breakdown.insuranceRupees),
            ),
            if (breakdown.tcsRupees > 0)
              _buildBreakdownLine(
                'TCS (1% above Rs. 10L)',
                _formatRupees(breakdown.tcsRupees),
              ),
            _buildBreakdownLine(
              'Registration, HSRP & FASTag',
              _formatRupees(breakdown.regFastagRupees),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, color: Color(0xFFE2E8F0)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total On-Road Price',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF059669),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      PriceFormatter.formatLakh(breakdown.totalOnRoadLakh),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF059669),
                      ),
                    ),
                    Text(
                      _formatRupees(breakdown.totalOnRoadRupees),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildCompactAdSlot(placement: 'onroad_breakup'),
          ],
        ),
      ),
    );
  }

  String _normalizeFuelCategory(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('electric') || lower.contains('kwh') || lower == 'ev') {
      return 'Electric';
    }
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('diesel')) return 'Diesel';
    if (lower.contains('petrol')) return 'Petrol';
    final trimmed = raw.trim();
    return trimmed.isEmpty ? 'Other' : trimmed;
  }

  String _normalizeTransmissionBucket(String rawTransmission) {
    final t = rawTransmission.trim().toLowerCase();
    if (t.isEmpty) return '';
    if (t.contains('automatic') ||
        t.contains('amt') ||
        t.contains('cvt') ||
        t.contains('dct') ||
        t.contains('ivt') ||
        t.contains('tc') ||
        t.contains('dsg') ||
        t.contains('torque converter')) {
      return 'Automatic';
    }
    return 'Manual';
  }

  void _showVariantPicker(List<CatalogVariant> variants) {
    if (variants.isEmpty) return;
    final orderedCategories = <String>[
      'Petrol',
      'Diesel',
      'CNG',
      'Electric',
      'Hybrid',
    ];
    final presentSet = variants
        .map((v) => _normalizeFuelCategory(v.fuelType))
        .toSet();
    final fuelCategories = <String>[
      ...orderedCategories.where(presentSet.contains),
      ...presentSet.where((c) => !orderedCategories.contains(c)),
    ];
    final showFuelFilters = fuelCategories.length >= 2;

    const orderedTransmissions = ['Manual', 'Automatic'];
    final presentTransmissions = variants
        .map((v) => _normalizeTransmissionBucket(v.transmission))
        .where((t) => t.isNotEmpty)
        .toSet();
    final transmissionCategories = orderedTransmissions
        .where(presentTransmissions.contains)
        .toList();
    final showTransmissionFilters = transmissionCategories.length >= 2;

    final activeVariant =
        variants[_selectedVariantIndex.clamp(0, variants.length - 1)];
    String initialFuel = 'All';
    if (_selectedVariantFuelFilter != null &&
        (_selectedVariantFuelFilter == 'All' ||
            fuelCategories.contains(_selectedVariantFuelFilter))) {
      initialFuel = _selectedVariantFuelFilter!;
    } else if (showFuelFilters) {
      final activeCategory = _normalizeFuelCategory(activeVariant.fuelType);
      if (fuelCategories.contains(activeCategory)) {
        initialFuel = activeCategory;
      }
    }
    String selectedFuel = initialFuel;
    String selectedTransmission = 'All';
    if (_selectedVariantTransmissionFilter != null &&
        (_selectedVariantTransmissionFilter == 'All' ||
            transmissionCategories
                .contains(_selectedVariantTransmissionFilter))) {
      selectedTransmission = _selectedVariantTransmissionFilter!;
    }

    showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filteredEntries = variants.asMap().entries.where((e) {
              final fuelMatch = selectedFuel == 'All' ||
                  _normalizeFuelCategory(e.value.fuelType) == selectedFuel;
              final transMatch = selectedTransmission == 'All' ||
                  _normalizeTransmissionBucket(e.value.transmission) ==
                      selectedTransmission;
              return fuelMatch && transMatch;
            }).toList();

            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Select Variant (${filteredEntries.length})',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Selected: ${activeVariant.variantName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF111827),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (showFuelFilters) ...[
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: fuelCategories.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, chipIdx) {
                          final label = chipIdx == 0
                              ? 'All'
                              : fuelCategories[chipIdx - 1];
                          final isActive = selectedFuel == label;
                          return GestureDetector(
                            onTap: () {
                              _selectedVariantFuelFilter = label;
                              setModalState(() => selectedFuel = label);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isActive
                                        ? Colors.white
                                        : const Color(0xFF374151),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (showTransmissionFilters) ...[
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: transmissionCategories.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, chipIdx) {
                          final label = chipIdx == 0
                              ? 'All'
                              : transmissionCategories[chipIdx - 1];
                          final isActive = selectedTransmission == label;
                          return GestureDetector(
                            onTap: () {
                              _selectedVariantTransmissionFilter = label;
                              setModalState(() => selectedTransmission = label);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFFEFEFEF),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isActive
                                        ? Colors.white
                                        : const Color(0xFF374151),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (filteredEntries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'No variants match this filter.',
                            style: TextStyle(
                              color: Color(0xFF6B7280),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: () {
                              _selectedVariantFuelFilter = 'All';
                              _selectedVariantTransmissionFilter = 'All';
                              setModalState(() {
                                selectedFuel = 'All';
                                selectedTransmission = 'All';
                              });
                            },
                            child: const Text(
                              'Reset Filters',
                              style: TextStyle(
                                color: Color(0xFF111827),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: filteredEntries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final entry = filteredEntries[idx];
                        final origIdx = entry.key;
                        final v = entry.value;
                        final selected = origIdx == _selectedVariantIndex ||
                            v.id == activeVariant.id ||
                            v.variantName == activeVariant.variantName;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.of(ctx).pop(origIdx),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: selected
                                ? BoxDecoration(
                                    color: const Color(0xFFF3F4F6),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFF111827),
                                      width: 1.5,
                                    ),
                                  )
                                : null,
                            child: Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked,
                                  color: selected
                                      ? const Color(0xFF111827)
                                      : const Color(0xFFCBD5E1),
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          Text(
                                            v.variantName,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              color: selected
                                                  ? const Color(0xFF111827)
                                                  : const Color(0xFF111827),
                                            ),
                                          ),
                                          if (selected)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF111827),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: const Text(
                                                'Selected',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${normalizeDisplayFuel(v.fuelType)} • ${v.transmission}'
                                        '${v.mileageDisplay != null ? ' • ${v.mileageDisplay}' : ''}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF6B7280),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  PriceFormatter.formatLakh(
                                    v.exShowroomPriceLakh,
                                    shortLakh: true,
                                  ),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: selected
                                        ? const Color(0xFF111827)
                                        : const Color(0xFF111827),
                                  ),
                                ),
                              ],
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
    ).then((picked) {
      if (picked != null && mounted) {
        setState(() {
          _selectedVariantIndex = picked;
          _isOnRoadExpanded = false;
        });
      }
    });
  }

  bool _hasValidPrice(CatalogModel model, CatalogVariant? selectedVariant) {
    final price = selectedVariant != null &&
            selectedVariant.estimatedOnRoadLakh > 0
        ? selectedVariant.estimatedOnRoadLakh
        : (selectedVariant != null && selectedVariant.exShowroomPriceLakh > 0
            ? selectedVariant.exShowroomPriceLakh
            : model.startingPriceLakh);
    return price > 0;
  }

  OnRoadPriceBreakdown _computeOnRoadBreakdown(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    final exShowroomLakh =
        selectedVariant != null && selectedVariant.exShowroomPriceLakh > 0
            ? selectedVariant.exShowroomPriceLakh
            : (model.startingPriceLakh > 0 ? model.startingPriceLakh : 0.0);
    final fuel = selectedVariant?.fuelType ??
        (model.fuelTypes.isNotEmpty ? model.fuelTypes.first : 'Petrol');
    return OnRoadPriceService.instance.calculateBreakdown(
      exShowroomLakh: exShowroomLakh,
      stateCode: _selectedStateCode,
      vehicleCategory: model.vehicleCategory,
      fuelType: fuel,
      engineCc: selectedVariant?.engineCc,
    );
  }

  Future<void> _showStatePickerSheet() async {
    final selectedCode = await _pickStateCodeSheet();
    if (selectedCode != null && mounted) {
      await OnRoadPriceService.instance
          .saveSelectedStateCode(selectedCode, autoDetected: false);
      if (!mounted) return;
      setState(() => _selectedStateCode = selectedCode);
    }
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
                                      .detectStateWithGps(saveResult: true);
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
                                  const TorqxMuscleCarLoader(
                                    compact: true,
                                    height: 22,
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
                                        borderRadius: BorderRadius.circular(99),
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

  Widget _buildInlineEmiPanel(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    final breakdown = _computeOnRoadBreakdown(model, selectedVariant);
    if (model.isDiscontinued || breakdown.totalOnRoadLakh <= 0) {
      return const SizedBox.shrink();
    }
    final totalPrice = breakdown.totalOnRoadRupees.toDouble();
    final downPaymentRupees = totalPrice * _downPaymentPct / 100;
    final downPaymentLakh = downPaymentRupees / 100000;
    final loanAmount = totalPrice - downPaymentRupees;
    final loanPrincipalLakh = loanAmount / 100000;
    final r = _interestRate / 12 / 100;
    final n = _tenureMonths;
    final emi = r > 0
        ? (loanAmount * r * math.pow(1 + r, n)) / (math.pow(1 + r, n) - 1)
        : loanAmount / n;
    final totalPayableRupees = emi * n;
    final totalPayableLakh = totalPayableRupees / 100000;
    final totalInterestLakh =
        math.max(0.0, totalPayableRupees - loanAmount) / 100000;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${selectedVariant?.variantName ?? model.modelName} • ${breakdown.stateName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Monthly EMI',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_formatRupees(emi.round())}/mo',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0038A8),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildBreakdownLine(
              'Down Payment (${_downPaymentPct.round()}%)',
              PriceFormatter.formatLakh(downPaymentLakh),
            ),
            _buildBreakdownLine(
              'Loan Principal',
              PriceFormatter.formatLakh(loanPrincipalLakh),
            ),
            _buildBreakdownLine(
              'Total Interest ($_tenureMonths mos)',
              PriceFormatter.formatLakh(totalInterestLakh),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Divider(height: 1, color: Color(0xFFE2E8F0)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Payable',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                Text(
                  PriceFormatter.formatLakh(totalPayableLakh),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0038A8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Down Payment: ${_downPaymentPct.round()}% (${PriceFormatter.formatLakh(downPaymentLakh)})',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: Color(0xFF374151),
              ),
            ),
            Slider(
              value: _downPaymentPct,
              min: 10,
              max: 60,
              divisions: 10,
              activeColor: const Color(0xFF0038A8),
              onChanged: (v) => setState(() => _downPaymentPct = v),
            ),
            Text(
              'Interest Rate: ${_interestRate.toStringAsFixed(1)}% p.a.',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: Color(0xFF374151),
              ),
            ),
            Slider(
              value: _interestRate,
              min: 7.0,
              max: 15.0,
              divisions: 16,
              activeColor: const Color(0xFF0038A8),
              onChanged: (v) => setState(() => _interestRate = v),
            ),
            Text(
              'Tenure: $_tenureMonths months (${(_tenureMonths / 12).toStringAsFixed(0)} yrs)',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: Color(0xFF374151),
              ),
            ),
            Slider(
              value: _tenureMonths.toDouble(),
              min: 12,
              max: 84,
              divisions: 6,
              activeColor: const Color(0xFF0038A8),
              onChanged: (v) => setState(() => _tenureMonths = v.round()),
            ),
            const SizedBox(height: 6),
            _buildCompactAdSlot(placement: 'emi_calculator'),
          ],
        ),
      ),
    );
  }

  /// Reusable compact sponsored/ad banner slot (56px height) ready to swap in
  /// either a direct ad from `GET /api/ads/active?placement=<placement>` or a
  /// Google AdMob `BannerAd` widget on Android/iOS.
  Widget _buildCompactAdSlot({required String placement}) {
    final isEmi = placement == 'emi_calculator';
    final headline = isEmi
        ? 'Compare Auto Loan & Bank EMI Offers'
        : 'Compare Car Insurance & Showroom Deals';
    final subline = isEmi
        ? 'Direct partner rates • Instant eligibility'
        : 'Zero-dep quotes & dealer add-ons';

    return Container(
      height: 56,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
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
          Center(
            child: Padding(
              padding: const EdgeInsets.only(left: 28, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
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

  @override
  Widget build(BuildContext context) {
    final model = _detail?.model ?? widget.initialModel;
    final variants = _detail?.variants ?? const <CatalogVariant>[];
    final selectedVariant = variants.isNotEmpty
        ? variants[_selectedVariantIndex.clamp(0, variants.length - 1)]
        : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: TorqXBrandHeader(
        title: model?.displayTitle ?? 'Vehicle Details',
        showBackButton: true,
        trailing: model != null
            ? IconButton(
                icon: const Icon(Icons.share_outlined, color: Colors.white),
                onPressed: () {
                  final pricePart = model.startingPriceLakh > 0
                      ? ' (${model.formattedPrice})'
                      : '';
                  Share.share(
                    '${model.displayTitle}$pricePart — Explore specs & variants on TorqX Auto!',
                  );
                },
              )
            : null,
      ),
      body: model == null && _loading
          ? const Center(
              child: TorqxMuscleCarLoader(
                message: 'Loading vehicle details...',
              ),
            )
          : model == null
              ? const Center(child: Text('Vehicle not found in local catalog.'))
              : ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                  children: [
                    _buildTopTitleHeader(model),
                    const SizedBox(height: 10),
                    _buildShowcaseCard(model, variants, selectedVariant),
                    _buildEstEmiOfferCard(model, selectedVariant),
                    const SizedBox(height: 12),
                    _buildOverviewStatsSection(model, selectedVariant),
                    const SizedBox(height: 12),
                    _buildQuickToolsSection(model, selectedVariant),
                    if (model.quickSummary != null &&
                        model.quickSummary!.trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _buildOverviewCard(model),
                    ],
                    const SizedBox(height: 12),
                    _buildVariantsSection(model, variants, selectedVariant),
                    _buildRelatedVehiclesSection(model),
                  ],
                ),
    );
  }

  Widget _buildTopTitleHeader(CatalogModel model) {
    final bodyLabel = (model.bodyType != null &&
            model.bodyType!.trim().isNotEmpty &&
            model.bodyType!.trim().toUpperCase() != 'N/A')
        ? model.bodyType!.trim()
        : (model.vehicleCategory == 'bike' ? 'Two-Wheeler' : 'Car');
    final subtitle = model.vehicleCategory == 'bike'
        ? 'A dynamic $bodyLabel built for Indian roads'
        : 'A versatile ${model.seatingCapacity}-seater $bodyLabel';

    final priceRangeShort = model.startingPriceLakh > 0
        ? PriceFormatter.formatLakhRange(
            model.startingPriceLakh,
            model.maxPriceLakh,
            shortLakh: true,
          )
        : 'Price N/A';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BrandModelsScreen(
                          brand: CatalogBrand(
                            brand: model.brand,
                            slug: model.brand
                                .toLowerCase()
                                .replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
                            vehicleCategory: model.vehicleCategory,
                            logoUrl: _brandLogoUrl ?? '',
                            modelCount: 0,
                          ),
                          category: model.vehicleCategory,
                        ),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFFE5E7EB),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_brandLogoUrl != null) ...[
                          CachedNetworkImage(
                            imageUrl: _brandLogoUrl!,
                            height: 18,
                            width: 22,
                            fit: BoxFit.contain,
                            errorWidget: (_, _, _) => const SizedBox.shrink(),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            model.brand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF374151),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (priceRangeShort != 'Price N/A') ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFFE5E7EB),
                    width: 1,
                  ),
                ),
                child: Text(
                  priceRangeShort,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Text(
          model.displayTitle,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: Color(0xFF111827),
            height: 1.15,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.5,
            color: Color(0xFF4B5563),
            fontWeight: FontWeight.w500,
          ),
        ),
        if (model.isDiscontinued) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFE5E7EB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              model.discontinuedLabel,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF374151),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildShowcaseCard(
    CatalogModel model,
    List<CatalogVariant> variants,
    CatalogVariant? selectedVariant,
  ) {
    final images = _heroImages(model);
    final selectedColor = (_selectedColorIndex != null &&
            _selectedColorIndex! >= 0 &&
            _selectedColorIndex! < model.colorOptions.length)
        ? model.colorOptions[_selectedColorIndex!]
        : null;
    final selectedColorUrl =
        ((selectedColor?['image_url'] ?? selectedColor?['imageUrl'] ?? '')
                .toString())
            .trim();

    final activeViewLabel = _activeHeroLabel(model);
    final topLeftLabel = selectedVariant != null
        ? 'VARIANT: ${selectedVariant.variantName.toUpperCase()}'
        : (activeViewLabel.isNotEmpty
            ? activeViewLabel.toUpperCase()
            : model.brand.toUpperCase());

    final hasValidPrice = _hasValidPrice(model, selectedVariant);
    final breakdown = _computeOnRoadBreakdown(model, selectedVariant);
    final exShowroomLakh = breakdown.exShowroomLakh;
    final onRoadLakh = breakdown.totalOnRoadLakh;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            topLeftLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: double.infinity,
              height: 230,
              color: const Color(0xFFE8EAED),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (selectedColorUrl.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => VehicleGalleryScreen(
                              model: model,
                              initialTabIndex: 1,
                            ),
                          ),
                        );
                      },
                      child: CachedNetworkImage(
                        key: ValueKey(selectedColorUrl),
                        imageUrl: selectedColorUrl,
                        fit: BoxFit.contain,
                        placeholder: (_, _) => const Center(
                          child: TorqxMuscleCarLoader(
                            message: 'Loading vehicle details...',
                            height: 80,
                          ),
                        ),
                        errorWidget: (_, _, _) => const Icon(
                          Icons.directions_car_outlined,
                          size: 56,
                          color: Colors.grey,
                        ),
                      ),
                    )
                  else
                    PageView.builder(
                      controller: _heroPageController,
                      itemCount: images.length,
                      onPageChanged: (idx) =>
                          setState(() => _heroPageIndex = idx),
                      itemBuilder: (context, idx) {
                        return GestureDetector(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => VehicleGalleryScreen(
                                  model: model,
                                  initialTabIndex: 0,
                                ),
                              ),
                            );
                          },
                          child: CachedNetworkImage(
                            key: ValueKey(images[idx]),
                            imageUrl: images[idx],
                            fit: BoxFit.cover,
                            placeholder: (_, _) => const Center(
                              child: TorqxMuscleCarLoader(
                                message: 'Loading vehicle details...',
                                height: 80,
                              ),
                            ),
                            errorWidget: (_, _, _) => const Icon(
                              Icons.directions_car_outlined,
                              size: 56,
                              color: Colors.grey,
                            ),
                          ),
                        );
                      },
                    ),
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: Row(
                      children: [
                        if (_show360Feature &&
                            (model.galleryImages.length > 1 ||
                                model.colorOptions.length > 1))
                          _FloatingHeroButton(
                            tooltip: '360° Exterior View',
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => Vehicle360Screen(model: model),
                                ),
                              );
                            },
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.threesixty_rounded,
                                    size: 18, color: Color(0xFF111827)),
                                Text(
                                  '360°',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                    height: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (model.colorOptions.isNotEmpty) ...[
                          if (_show360Feature &&
                              (model.galleryImages.length > 1 ||
                                  model.colorOptions.length > 1))
                            const SizedBox(width: 8),
                          _FloatingHeroButton(
                            tooltip: 'Colour Options',
                            active: _showColourStrip,
                            onTap: () {
                              setState(() {
                                _showColourStrip = !_showColourStrip;
                                if (!_showColourStrip) {
                                  _selectedColorIndex = null;
                                } else {
                                  _selectedColorIndex ??= 0;
                                  _heroPageIndex = 0;
                                }
                              });
                            },
                            child: Icon(
                              Icons.palette_outlined,
                              size: 20,
                              color: _showColourStrip
                                  ? const Color(0xFFE11D48)
                                  : const Color(0xFF111827),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (activeViewLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Center(
              child: Text(
                activeViewLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF475569),
                ),
              ),
            ),
          ],
          if (_showColourStrip && model.colorOptions.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildColourSwatchStrip(model),
          ],
          const SizedBox(height: 14),
          InkWell(
            onTap: variants.length > 1 ? () => _showVariantPicker(variants) : null,
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              selectedVariant?.variantName ?? model.modelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                            ),
                          ),
                          if (variants.length > 1) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: Color(0xFF6B7280),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        selectedVariant != null
                            ? '${normalizeDisplayFuel(selectedVariant.fuelType)} • ${selectedVariant.transmission}'
                            : model.fuelTypes.map(normalizeDisplayFuel).join(', '),
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (hasValidPrice) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  model.isDiscontinued
                      ? 'Last Recorded Ex-Showroom'
                      : 'Ex-Showroom Price',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: model.isDiscontinued
                        ? const Color(0xFF6B7280)
                        : const Color(0xFF4B5563),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  PriceFormatter.formatLakh(exShowroomLakh),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: model.isDiscontinued
                        ? const Color(0xFF374151)
                        : const Color(0xFF111827),
                  ),
                ),
              ],
            ),
            if (model.isDiscontinued) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Discontinued vehicle — price shown is the last recorded estimate.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () =>
                    setState(() => _isOnRoadExpanded = !_isOnRoadExpanded),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            const Text(
                              'On-Road Price',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                            ),
                            GestureDetector(
                              onTap: _showStatePickerSheet,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE5E7EB),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.location_on_outlined,
                                      size: 13,
                                      color: Color(0xFF374151),
                                    ),
                                    const SizedBox(width: 3),
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 110),
                                      child: Text(
                                        breakdown.stateName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF374151),
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 14,
                                      color: Color(0xFF4B5563),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Breakup',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    _isOnRoadExpanded
                                        ? Icons.keyboard_arrow_up_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: const Color(0xFF15803D),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        PriceFormatter.formatLakh(onRoadLakh),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0038A8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _buildOnRoadBreakdownBox(breakdown),
                ),
                crossFadeState: _isOnRoadExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 220),
              ),
            ],
          ],
        ],
      ),
    );
  }

  int _computeEmiForPrincipal(int principalRupees, int years) {
    if (principalRupees <= 0 || years <= 0) return 0;
    const double r = 9.5 / 12 / 100; // 9.5% p.a.
    final int n = years * 12;
    return ((principalRupees * r * math.pow(1 + r, n)) /
            (math.pow(1 + r, n) - 1))
        .round();
  }

  String _formatShortLakh(int rupees) {
    if (rupees >= 10000000) {
      return '₹${(rupees / 10000000).toStringAsFixed(2)} Cr';
    }
    if (rupees >= 100000) {
      return '₹${(rupees / 100000).toStringAsFixed(2)}L';
    }
    if (rupees >= 1000) {
      return '₹${(rupees / 1000).toStringAsFixed(1)}k';
    }
    return '₹$rupees';
  }

  String _formatPillEmi(int emiRupees) {
    if (emiRupees >= 1000) {
      return '₹${(emiRupees / 1000).toStringAsFixed(1)}k';
    }
    return '₹$emiRupees';
  }

  Widget _buildEstEmiOfferCard(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    if (model.isDiscontinued) return const SizedBox.shrink();
    final breakdown = _computeOnRoadBreakdown(model, selectedVariant);
    final int onRoadRupees = breakdown.totalOnRoadRupees > 0
        ? breakdown.totalOnRoadRupees
        : breakdown.exShowroomRupees;
    if (onRoadRupees <= 0) return const SizedBox.shrink();

    final int downPayment = (onRoadRupees * 0.20).round();
    final int principal = onRoadRupees - downPayment;
    if (principal <= 0) return const SizedBox.shrink();

    final int months = _selectedSnapshotYears * 12;
    final int monthlyEmi = _computeEmiForPrincipal(principal, _selectedSnapshotYears);
    if (monthlyEmi <= 0) return const SizedBox.shrink();

    final int totalInterest = math.max(0, (monthlyEmi * months) - principal);
    final int totalPayable = principal + totalInterest;
    final double principalRatio =
        totalPayable > 0 ? principal / totalPayable : 1.0;
    final int principalPct = (principalRatio * 100).round().clamp(1, 99);
    final int interestPct = (100 - principalPct).clamp(1, 99);

    const tenures = [3, 5, 7];

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_formatRupees(monthlyEmi)}/mo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Loan ${_formatShortLakh(principal)} · 20% down · ~9.5% p.a.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () => _handleGetEmiOffersTap(
                    model: model,
                    selectedVariant: selectedVariant,
                    breakdown: breakdown,
                    onRoadPrice: onRoadRupees,
                    tenureYears: _selectedSnapshotYears,
                    estimatedEmi: monthlyEmi,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0038A8),
                    side:
                        const BorderSide(color: Color(0xFF0038A8), width: 1.3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                  ),
                  child: const Text(
                    'Get EMI Offers',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (int i = 0; i < tenures.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final yrs = tenures[i];
                        final isSelected = yrs == _selectedSnapshotYears;
                        final pillEmi = _computeEmiForPrincipal(principal, yrs);
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () =>
                              setState(() => _selectedSnapshotYears = yrs),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFEFF6FF)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFFE2E8F0),
                                width: isSelected ? 1.2 : 1.0,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$yrs yrs · ${_formatPillEmi(pillEmi)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: isSelected
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    Expanded(
                      flex: principalPct,
                      child: Container(color: const Color(0xFF0038A8)),
                    ),
                    Expanded(
                      flex: interestPct,
                      child: Container(color: const Color(0xFFF59E0B)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFF0038A8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Principal ${_formatShortLakh(principal)} ($principalPct%)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Interest ${_formatShortLakh(totalInterest)} ($interestPct%)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Exact quotes depend on credit score',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _isEmiExpanded = true;
                      _isBreakupExpanded = false;
                    });
                    _scrollToSection(_emiSectionKey);
                  },
                  child: const Text(
                    'Customise ›',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0038A8),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleGetEmiOffersTap({
    required CatalogModel model,
    required CatalogVariant? selectedVariant,
    required OnRoadPriceBreakdown breakdown,
    required int onRoadPrice,
    required int tenureYears,
    required int estimatedEmi,
  }) async {
    final signedIn = await AuthService.instance.isSignedIn();
    if (!mounted) return;

    if (!signedIn) {
      final shouldSignIn = await showModalBottomSheet<bool>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetCtx) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sign in to receive personalised EMI offers',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please sign in to your TorqX Auto account so our loan team can send you personalized bank & dealer EMI offers.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(false),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0038A8),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Sign In'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      if (shouldSignIn != true || !mounted) return;
      final ok = await AuthService.instance.ensureSignedIn(context);
      if (!ok || !mounted) return;
    }

    final user = await AuthService.instance.getUser();
    if (!mounted) return;

    await _showEmiOfferConfirmationSheet(
      model: model,
      selectedVariant: selectedVariant,
      breakdown: breakdown,
      onRoadPrice: onRoadPrice,
      tenureYears: tenureYears,
      estimatedEmi: estimatedEmi,
      user: user,
    );
  }

  Future<void> _showEmiOfferConfirmationSheet({
    required CatalogModel model,
    required CatalogVariant? selectedVariant,
    required OnRoadPriceBreakdown breakdown,
    required int onRoadPrice,
    required int tenureYears,
    required int estimatedEmi,
    required AuthUser? user,
  }) async {
    final nameController = TextEditingController(text: user?.fullName ?? '');
    final rawDigits = (user?.phone ?? '').replaceAll(RegExp(r'\D'), '');
    final initialPhone = rawDigits.length >= 10
        ? rawDigits.substring(rawDigits.length - 10)
        : rawDigits;
    final phoneController = TextEditingController(text: initialPhone);
    final panController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    SubmitButtonState buttonState = SubmitButtonState.ready;
    String? submitError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isBusy = buttonState != SubmitButtonState.ready;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Get EMI Offers',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          IconButton(
                            onPressed: isBusy
                                ? null
                                : () => Navigator.of(sheetCtx).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              model.displayTitle,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            if (selectedVariant != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Variant: ${selectedVariant.variantName}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                            const SizedBox(height: 2),
                            Text(
                              'State: ${breakdown.stateName} · Tenure: $tenureYears yrs · Est. EMI: ${_formatRupees(estimatedEmi)}/mo',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0038A8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: nameController,
                        enabled: !isBusy,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Full Name',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: phoneController,
                        enabled: !isBusy,
                        keyboardType: TextInputType.number,
                        maxLength: 10,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Mobile Number (10 digits) *',
                          hintText: 'Enter 10-digit mobile number',
                          prefixText: '+91 ',
                          counterText: '',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        validator: (val) {
                          final digits =
                              (val ?? '').replaceAll(RegExp(r'\D'), '');
                          if (digits.isEmpty) {
                            return 'Mobile number is required.';
                          }
                          if (digits.length != 10) {
                            return 'Please enter a valid 10-digit phone number.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: panController,
                        enabled: !isBusy,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[a-zA-Z0-9]'),
                          ),
                          LengthLimitingTextInputFormatter(10),
                          _UpperCaseTextFormatter(),
                        ],
                        decoration: InputDecoration(
                          labelText: 'PAN Card Number',
                          hintText: 'ABCDE1234F',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        validator: (val) {
                          final pan = (val ?? '').trim().toUpperCase();
                          if (pan.isNotEmpty &&
                              !RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]{1}$')
                                  .hasMatch(pan)) {
                            return 'Enter valid 10-character PAN (e.g. ABCDE1234F)';
                          }
                          return null;
                        },
                      ),
                      if (submitError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          submitError!,
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      AnimatedSubmitButton(
                        state: buttonState,
                        label: 'Confirm & Get Offers',
                        successLabel: 'Success',
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) {
                            return;
                          }
                          FocusScope.of(ctx).unfocus();
                          setSheetState(() {
                            buttonState = SubmitButtonState.loading;
                            submitError = null;
                          });
                          try {
                            final headers =
                                await AuthService.instance.authHeaders();
                            final res = await http
                                .post(
                                  Uri.parse(
                                    '${ApiConfig.baseUrl}/leads/emi-offer',
                                  ),
                                  headers: headers,
                                  body: jsonEncode({
                                    'customer_name':
                                        nameController.text.trim(),
                                    'customer_email': user?.email ?? '',
                                    'customer_phone': phoneController.text
                                        .replaceAll(RegExp(r'\D'), ''),
                                    'pan_number':
                                        panController.text.trim().toUpperCase(),
                                    'vehicle_name': model.displayTitle,
                                    'variant_name':
                                        selectedVariant?.variantName ?? '',
                                    'state_name': breakdown.stateName,
                                    'on_road_price': onRoadPrice,
                                    'tenure_years': tenureYears,
                                    'estimated_emi': estimatedEmi,
                                  }),
                                )
                                .timeout(const Duration(seconds: 45));

                            Map<String, dynamic> body = const {};
                            try {
                              final decoded = jsonDecode(res.body);
                              if (decoded is Map<String, dynamic>) {
                                body = decoded;
                              }
                            } catch (_) {}

                            if (res.statusCode >= 200 &&
                                res.statusCode < 300 &&
                                body['success'] == true) {
                              if (!ctx.mounted) return;
                              setSheetState(() {
                                buttonState = SubmitButtonState.complete;
                              });
                              await Future<void>.delayed(
                                const Duration(milliseconds: 1800),
                              );
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                              }
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    backgroundColor: Color(0xFF059669),
                                    content: Text(
                                      'Request sent! Our loan team will contact you shortly.',
                                    ),
                                  ),
                                );
                              }
                            } else {
                              if (!ctx.mounted) return;
                              setSheetState(() {
                                buttonState = SubmitButtonState.ready;
                                submitError = body['message']?.toString() ??
                                    'Server returned ${res.statusCode}. Please try again.';
                              });
                            }
                          } on TimeoutException {
                            if (!ctx.mounted) return;
                            setSheetState(() {
                              buttonState = SubmitButtonState.ready;
                              submitError =
                                  'Server is waking up. Please tap submit again.';
                            });
                          } catch (e) {
                            if (!ctx.mounted) return;
                            setSheetState(() {
                              buttonState = SubmitButtonState.ready;
                              submitError =
                                  'Could not reach server. Please check your connection.';
                            });
                          }
                        },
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

    nameController.dispose();
    phoneController.dispose();
    panController.dispose();
  }

  Widget _buildOnRoadBreakdownBox(OnRoadPriceBreakdown breakdown) {
    final pctLabel = breakdown.effectiveRtoPct % 1 == 0
        ? breakdown.effectiveRtoPct.toStringAsFixed(0)
        : breakdown.effectiveRtoPct.toStringAsFixed(2);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBreakdownLine(
            'Ex-Showroom Price',
            _formatRupees(breakdown.exShowroomRupees),
          ),
          _buildBreakdownLine(
            'RTO & Road Tax ($pctLabel%)',
            _formatRupees(breakdown.rtoRoadTaxRupees),
          ),
          _buildBreakdownLine(
            'Comprehensive Insurance',
            _formatRupees(breakdown.insuranceRupees),
          ),
          if (breakdown.tcsRupees > 0)
            _buildBreakdownLine(
              'TCS (1% above ₹10L)',
              _formatRupees(breakdown.tcsRupees),
            ),
          _buildBreakdownLine(
            'Registration, HSRP & FASTag',
            _formatRupees(breakdown.regFastagRupees),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total Est. On-Road Price',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF059669),
                ),
              ),
              Text(
                _formatRupees(breakdown.totalOnRoadRupees),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF059669),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '*Indicative ${breakdown.stateName} estimate; exact RTO tax & insurance vary by state & dealer.',
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF4B5563),
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF111827),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _formatRupees(int rupees) {
    final s = rupees.abs().toString();
    if (s.length <= 3) {
      return rupees < 0 ? '-₹$s' : '₹$s';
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
    return rupees < 0 ? '-₹$formatted' : '₹$formatted';
  }

  Widget _buildOverviewStatsSection(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    final typeText = (model.bodyType != null &&
            model.bodyType!.trim().isNotEmpty &&
            model.bodyType!.trim().toUpperCase() != 'N/A')
        ? model.bodyType!.trim()
        : (model.vehicleCategory == 'bike' ? '2-Wheeler' : 'Car');

    final engineText = selectedVariant?.engineCc != null &&
            selectedVariant!.engineCc! > 0
        ? '${selectedVariant.engineCc} cc'
        : (model.engineSummary != null &&
                model.engineSummary!.trim().isNotEmpty &&
                model.engineSummary!.trim().toUpperCase() != 'N/A'
            ? model.engineSummary!.trim()
            : '—');

    final fuelText = selectedVariant != null &&
            selectedVariant.fuelType.trim().isNotEmpty
        ? normalizeDisplayFuel(selectedVariant.fuelType)
        : (model.fuelTypes.isNotEmpty
            ? normalizeDisplayFuel(model.fuelTypes.first)
            : 'Petrol');

    final statusBadge = model.isDiscontinued
        ? 'DISCONTINUED'
        : '▲ ${model.launchStatus.toUpperCase()}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Type',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        typeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: model.isDiscontinued
                              ? const Color(0xFFF3F4F6)
                              : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          statusBadge,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: model.isDiscontinued
                                ? const Color(0xFF4B5563)
                                : const Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(
                  width: 24,
                  thickness: 1,
                  color: Color(0xFFE5E7EB),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Engine',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        engineText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(
                  width: 24,
                  thickness: 1,
                  color: Color(0xFFE5E7EB),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Fuel',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        fuelText,
                        maxLines: 3,
                        softWrap: true,
                        overflow: TextOverflow.visible,
                        style: TextStyle(
                          fontSize: fuelText.length > 24
                              ? 11.5
                              : (fuelText.length > 16 ? 12.5 : 15),
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickToolsSection(
    CatalogModel model,
    CatalogVariant? selectedVariant,
  ) {
    final hasValidPrice = _hasValidPrice(model, selectedVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            children: [
              if (!model.isDiscontinued && hasValidPrice) ...[
                Column(
                  key: _emiSectionKey,
                  children: [
                    _NextMoveRow(
                      icon: Icons.calculate_outlined,
                      title: 'EMI Calculator',
                      subtitle: 'Customise down payment & tenure',
                      buttonLabel: _isEmiExpanded ? 'Hide' : 'Calculate',
                      isExpanded: _isEmiExpanded,
                      onPressed: () {
                        final willExpand = !_isEmiExpanded;
                        setState(() {
                          _isEmiExpanded = willExpand;
                          if (willExpand) {
                            _isBreakupExpanded = false;
                          }
                        });
                        if (willExpand) {
                          _scrollToSection(_emiSectionKey);
                        }
                      },
                    ),
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 220),
                      crossFadeState: _isEmiExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      firstChild: const SizedBox(width: double.infinity),
                      secondChild: _buildInlineEmiPanel(model, selectedVariant),
                    ),
                  ],
                ),
                const Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: Color(0xFFF1F5F9),
                ),
              ],
              _NextMoveRow(
                icon: Icons.compare_arrows_rounded,
                title: 'Compare Vehicle',
                subtitle: 'Side-by-side with rivals',
                buttonLabel: 'Compare',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CompareScreen(
                        category: model.vehicleCategory,
                        initialModel: model,
                        showBackButton: true,
                      ),
                    ),
                  );
                },
              ),
              if (!model.isDiscontinued && hasValidPrice) ...[
                const Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: Color(0xFFF1F5F9),
                ),
                Column(
                  key: _breakupSectionKey,
                  children: [
                    _NextMoveRow(
                      icon: Icons.receipt_long_outlined,
                      title: 'On-Road Price Breakup',
                      subtitle: 'Ex-showroom, RTO & insurance',
                      buttonLabel: _isBreakupExpanded ? 'Hide' : 'View',
                      isExpanded: _isBreakupExpanded,
                      onPressed: () {
                        final willExpand = !_isBreakupExpanded;
                        setState(() {
                          _isBreakupExpanded = willExpand;
                          if (willExpand) {
                            _isEmiExpanded = false;
                          }
                        });
                        if (willExpand) {
                          _scrollToSection(_breakupSectionKey);
                        }
                      },
                    ),
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 220),
                      crossFadeState: _isBreakupExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      firstChild: const SizedBox(width: double.infinity),
                      secondChild:
                          _buildInlineBreakupPanel(model, selectedVariant),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewCard(CatalogModel model) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Overview',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            model.quickSummary!,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: Color(0xFF374151),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVariantsSection(
    CatalogModel model,
    List<CatalogVariant> variants,
    CatalogVariant? selectedVariant,
  ) {
    const orderedCategories = ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'];
    final presentSet =
        variants.map((v) => _normalizeFuelCategory(v.fuelType)).toSet();
    final fuelCategories = <String>[
      ...orderedCategories.where(presentSet.contains),
      ...presentSet.where((c) => !orderedCategories.contains(c)),
    ];

    const orderedTransmissions = ['Manual', 'Automatic'];
    final presentTransmissions = variants
        .map((v) => _normalizeTransmissionBucket(v.transmission))
        .where((t) => t.isNotEmpty)
        .toSet();
    final transmissionCategories = orderedTransmissions
        .where(presentTransmissions.contains)
        .toList();

    final filteredEntries = variants.asMap().entries.where((e) {
      final v = e.value;
      final fuelMatch = _variantsSectionFuelFilter == 'All' ||
          _normalizeFuelCategory(v.fuelType) == _variantsSectionFuelFilter;
      final transMatch = _variantsSectionTransmissionFilter == 'All' ||
          _normalizeTransmissionBucket(v.transmission) ==
              _variantsSectionTransmissionFilter;
      return fuelMatch && transMatch;
    }).toList();

    // Pin the currently selected variant to index 0 if present in the filtered list
    if (selectedVariant != null && filteredEntries.length > 1) {
      final selPos = filteredEntries.indexWhere(
        (e) => e.value.id == selectedVariant.id || e.key == _selectedVariantIndex,
      );
      if (selPos > 0) {
        final selectedEntry = filteredEntries.removeAt(selPos);
        filteredEntries.insert(0, selectedEntry);
      }
    }

    final hasMoreThanFive = filteredEntries.length > 5;
    final visibleEntries =
        (!_showAllVariants && hasMoreThanFive)
            ? filteredEntries.take(5).toList()
            : filteredEntries;

    return Container(
      key: _variantsSectionKey,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Variants',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          if (fuelCategories.length >= 2) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: fuelCategories.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final label = idx == 0 ? 'All' : fuelCategories[idx - 1];
                  final active = _variantsSectionFuelFilter == label;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _variantsSectionFuelFilter = label;
                      _showAllVariants = false;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFF0038A8)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Center(
                        child: Text(
                          label,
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
                },
              ),
            ),
          ],
          if (transmissionCategories.length >= 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: transmissionCategories.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final label =
                      idx == 0 ? 'All' : transmissionCategories[idx - 1];
                  final active = _variantsSectionTransmissionFilter == label;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _variantsSectionTransmissionFilter = label;
                      _showAllVariants = false;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFF0038A8)
                            : const Color(0xFFEFEFEF),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Center(
                        child: Text(
                          label,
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
                },
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: TorqxMuscleCarLoader(
                  message: 'Loading variants & specs...',
                ),
              ),
            )
          else if (variants.isEmpty)
            const Text(
              'No variant breakdown available.',
              style: TextStyle(color: Color(0xFF6B7280)),
            )
          else if (filteredEntries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'No variants match this filter.',
                      style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () => setState(() {
                        _variantsSectionFuelFilter = 'All';
                        _variantsSectionTransmissionFilter = 'All';
                        _showAllVariants = false;
                      }),
                      child: const Text(
                        'Reset Filters',
                        style: TextStyle(
                          color: Color(0xFF111827),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleEntries.length,
              itemBuilder: (context, idx) {
                final entry = visibleEntries[idx];
                final origIdx = entry.key;
                final v = entry.value;
                final isSelected = selectedVariant != null &&
                    (v.id == selectedVariant.id ||
                        origIdx == _selectedVariantIndex);
                final variantBreakdown = _computeOnRoadBreakdown(model, v);
                final rawFuel = normalizeDisplayFuel(v.fuelType);
                final shortFuel = rawFuel.toLowerCase().contains('plug-in hybrid')
                    ? 'Plug-in Hybrid'
                    : rawFuel;
                final specSummary =
                    '$shortFuel • ${v.transmission}'
                    '${v.mileageDisplay != null ? ' • ${v.mileageDisplay}' : ''}';

                return Container(
                  margin: EdgeInsets.only(
                    bottom: idx == visibleEntries.length - 1 ? 0 : 10,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFF4F8FF)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF0038A8)
                          : const Color(0xFFE5E7EB),
                      width: isSelected ? 1.5 : 1.0,
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        setState(() {
                          _selectedVariantIndex = origIdx;
                          _isOnRoadExpanded = false;
                        });
                        if (_scrollController.hasClients) {
                          _scrollController.animateTo(
                            0,
                            duration: const Duration(milliseconds: 350),
                            curve: Curves.easeOut,
                          );
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    v.variantName,
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF111827),
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                                if (v.exShowroomPriceLakh > 0) ...[
                                  const SizedBox(width: 12),
                                  Text(
                                    '₹${v.exShowroomPriceLakh.toStringAsFixed(2)} L',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0038A8),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                if (isSelected)
                                  Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0038A8),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      '✓ Selected',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    specSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: v.exShowroomPriceLakh > 0
                                      ? Text(
                                          model.isDiscontinued
                                              ? 'Last recorded ex-showroom'
                                              : 'Est. On-Road: ₹${variantBreakdown.totalOnRoadLakh.toStringAsFixed(2)} Lakh',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: model.isDiscontinued
                                                ? FontWeight.w500
                                                : FontWeight.w600,
                                            color: model.isDiscontinued
                                                ? const Color(0xFF6B7280)
                                                : const Color(0xFF059669),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => VariantDetailScreen(
                                          model: model,
                                          variant: v,
                                        ),
                                      ),
                                    );
                                    final latestState = await OnRoadPriceService
                                        .instance
                                        .getSavedStateCode();
                                    if (mounted &&
                                        latestState != _selectedStateCode) {
                                      setState(
                                        () => _selectedStateCode = latestState,
                                      );
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: const Color(0xFFBFDBFE),
                                      ),
                                    ),
                                    child: const Text(
                                      'Specs ›',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0038A8),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (hasMoreThanFive) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      setState(() => _showAllVariants = !_showAllVariants),
                  icon: Icon(
                    _showAllVariants
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                  ),
                  label: Text(_showAllVariants ? 'Show Less' : 'View More'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0038A8),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF0038A8), width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRelatedVehiclesSection(CatalogModel model) {
    if (_relatedVehicles.isEmpty) {
      return const SizedBox.shrink();
    }

    final rawBodyType = (model.bodyType ?? '').trim();
    final showSegmentPill = rawBodyType.isNotEmpty &&
        rawBodyType.toUpperCase() != 'N/A' &&
        rawBodyType.toLowerCase() != 'null';

    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'You May Also Like',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              if (showSegmentPill)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    rawBodyType,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 156,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: _relatedVehicles.length,
              itemBuilder: (context, index) {
                final item = _relatedVehicles[index];
                return Container(
                  width: 148,
                  margin: EdgeInsets.only(
                    right: index == _relatedVehicles.length - 1 ? 0 : 10,
                  ),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ModelDetailScreen(
                              slug: item.slug,
                              initialModel: item,
                            ),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              height: 76,
                              width: double.infinity,
                              child: CachedNetworkImage(
                                imageUrl: item.cardImageUrl,
                                fit: BoxFit.contain,
                                placeholder: (_, _) => const Center(
                                  child: TorqxMuscleCarLoader(
                                    compact: true,
                                    height: 36,
                                  ),
                                ),
                                errorWidget: (_, _, _) => Icon(
                                  item.vehicleCategory == 'bike'
                                      ? Icons.two_wheeler_rounded
                                      : Icons.directions_car_rounded,
                                  size: 36,
                                  color: Colors.grey.shade400,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                            ),
                            if (item.startingPriceLakh > 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                PriceFormatter.formatLakh(
                                  item.startingPriceLakh,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColourSwatchStrip(CatalogModel model) {
    final colors = model.colorOptions;
    final activeIdx = (_selectedColorIndex ?? 0).clamp(0, colors.length - 1);
    final activeName = (colors[activeIdx]['name'] ?? 'Colour').toString();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                activeName,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: Color(0xFF111827),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(() {
                  _showColourStrip = false;
                  _selectedColorIndex = null;
                }),
                child: const Text(
                  'Reset to Gallery',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: colors.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, idx) {
                final hex = (colors[idx]['hex'] ?? '').toString();
                final isSelected = idx == activeIdx;
                return GestureDetector(
                  onTap: () => setState(() {
                    _selectedColorIndex = idx;
                    _heroPageIndex = 0;
                  }),
                  child: Container(
                    width: 32,
                    height: 32,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF0038A8)
                            : Colors.grey.shade300,
                        width: isSelected ? 2.2 : 1,
                      ),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _parseHex(hex),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _NextMoveRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final bool? isExpanded;
  final VoidCallback onPressed;

  const _NextMoveRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    this.isExpanded,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: Color(0xFFEFF6FF),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: const Color(0xFF0038A8)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0038A8),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFF0038A8), width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    buttonLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (isExpanded != null) ...[
                    const SizedBox(width: 2),
                    Icon(
                      isExpanded!
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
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
}

class _FloatingHeroButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final String tooltip;
  final bool active;

  const _FloatingHeroButton({
    required this.child,
    required this.onTap,
    required this.tooltip,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: CircleBorder(
          side: active
              ? const BorderSide(color: Color(0xFFE11D48), width: 1.5)
              : BorderSide.none,
        ),
        elevation: 3,
        shadowColor: Colors.black26,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
