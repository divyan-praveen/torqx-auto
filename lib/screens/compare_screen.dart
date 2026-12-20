import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../services/on_road_price_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'model_detail_screen.dart';

class CompareScreen extends StatefulWidget {
  final String category;
  final CatalogModel? initialModel;
  final CatalogModel? initialLeft;
  final CatalogModel? initialRight;
  final bool scrollToPopular;
  final bool showBackButton;

  const CompareScreen({
    super.key,
    this.category = 'car',
    this.initialModel,
    this.initialLeft,
    this.initialRight,
    this.scrollToPopular = false,
    this.showBackButton = false,
  });

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _popularComparisonsKey = GlobalKey();
  final List<CatalogModel> _selected = [];
  List<VehicleComparisonPair> _popularPairs = const [];
  List<CatalogVariant> _variants1 = const [];
  List<CatalogVariant> _variants2 = const [];
  CatalogVariant? _selectedVariant1;
  CatalogVariant? _selectedVariant2;
  String? _selectedFuelFilter1;
  String? _selectedFuelFilter2;
  String? _selectedTransmissionFilter1;
  String? _selectedTransmissionFilter2;
  bool _loadingInitial = true;
  bool _showDifferencesOnly = false;
  String _selectedStateCode = OnRoadPriceService.instance.cachedStateCode;

  @override
  void initState() {
    super.initState();
    _loadStateCode();
    _loadDefaultComparison();
    _loadPopularComparisons();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPopularComparisons() async {
    final pairs = await CatalogDbService.instance.getDailyComparisonPairs(
      category: widget.category,
      limit: 10,
    );
    if (!mounted) return;
    setState(() => _popularPairs = pairs);
  }

  Future<void> _loadPair(VehicleComparisonPair pair) async {
    final vList1 =
        await CatalogDbService.instance.getVariantsForModel(pair.left.id);
    final vList2 =
        await CatalogDbService.instance.getVariantsForModel(pair.right.id);
    if (!mounted) return;
    setState(() {
      _selected
        ..clear()
        ..add(pair.left)
        ..add(pair.right);
      _variants1 = vList1;
      _variants2 = vList2;
      _selectedVariant1 = vList1.isNotEmpty ? vList1.first : null;
      _selectedVariant2 = vList2.isNotEmpty ? vList2.first : null;
      _selectedFuelFilter1 = null;
      _selectedFuelFilter2 = null;
      _selectedTransmissionFilter1 = null;
      _selectedTransmissionFilter2 = null;
    });
    _saveComparisonState();
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _loadStateCode() async {
    final code = await OnRoadPriceService.instance.detectUserStateOnce();
    if (!mounted) return;
    setState(() => _selectedStateCode = code);
  }

  @override
  void didUpdateWidget(covariant CompareScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      setState(() => _loadingInitial = true);
      _loadDefaultComparison();
      _loadPopularComparisons();
    }
  }

  Future<void> _saveComparisonState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cat = widget.category == 'bike' ? 'bike' : 'car';
      if (_selected.isNotEmpty) {
        await prefs.setString('compare_${cat}_slot1_slug', _selected[0].slug);
        if (_selectedVariant1 != null) {
          await prefs.setInt(
              'compare_${cat}_slot1_variant', _selectedVariant1!.id);
        }
        if (_selectedTransmissionFilter1 != null) {
          await prefs.setString(
              'compare_${cat}_slot1_tx', _selectedTransmissionFilter1!);
        } else {
          await prefs.remove('compare_${cat}_slot1_tx');
        }
      }
      if (_selected.length > 1) {
        await prefs.setString('compare_${cat}_slot2_slug', _selected[1].slug);
        if (_selectedVariant2 != null) {
          await prefs.setInt(
              'compare_${cat}_slot2_variant', _selectedVariant2!.id);
        }
        if (_selectedTransmissionFilter2 != null) {
          await prefs.setString(
              'compare_${cat}_slot2_tx', _selectedTransmissionFilter2!);
        } else {
          await prefs.remove('compare_${cat}_slot2_tx');
        }
      }
    } catch (_) {}
  }

  Future<void> _loadDefaultComparison() async {
    final popular = await CatalogDbService.instance.searchModels(
      category: widget.category,
      limit: 4,
    );
    final chosen = <CatalogModel>[];
    CatalogVariant? restoredV1;
    CatalogVariant? restoredV2;
    String? restoredTx1;
    String? restoredTx2;
    List<CatalogVariant>? vList1;
    List<CatalogVariant>? vList2;

    if (widget.initialLeft != null && widget.initialRight != null) {
      chosen.add(widget.initialLeft!);
      if (widget.initialRight!.id != widget.initialLeft!.id) {
        chosen.add(widget.initialRight!);
      }
    } else if (widget.initialModel != null) {
      chosen.add(widget.initialModel!);
      for (final m in popular) {
        if (m.id != widget.initialModel!.id) {
          chosen.add(m);
          break;
        }
      }
    } else {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cat = widget.category == 'bike' ? 'bike' : 'car';
        final slug1 = prefs.getString('compare_${cat}_slot1_slug');
        final varId1 = prefs.getInt('compare_${cat}_slot1_variant');
        final slug2 = prefs.getString('compare_${cat}_slot2_slug');
        final varId2 = prefs.getInt('compare_${cat}_slot2_variant');
        restoredTx1 = prefs.getString('compare_${cat}_slot1_tx');
        restoredTx2 = prefs.getString('compare_${cat}_slot2_tx');

        if (slug1 != null && slug1.isNotEmpty) {
          final d1 = await CatalogDbService.instance.getModelDetail(slug1);
          if (d1 != null && d1.model.vehicleCategory == cat) {
            chosen.add(d1.model);
            vList1 = d1.variants;
            if (varId1 != null) {
              for (final v in d1.variants) {
                if (v.id == varId1) {
                  restoredV1 = v;
                  break;
                }
              }
            }
          }
        }
        if (slug2 != null && slug2.isNotEmpty) {
          final d2 = await CatalogDbService.instance.getModelDetail(slug2);
          if (d2 != null && d2.model.vehicleCategory == cat) {
            if (chosen.isEmpty) {
              chosen.add(d2.model);
              vList1 = d2.variants;
            } else {
              chosen.add(d2.model);
              vList2 = d2.variants;
              if (varId2 != null) {
                for (final v in d2.variants) {
                  if (v.id == varId2) {
                    restoredV2 = v;
                    break;
                  }
                }
              }
            }
          }
        }
      } catch (_) {}

      for (final m in popular) {
        if (chosen.length >= 2) break;
        if (!chosen.any((c) => c.id == m.id)) {
          chosen.add(m);
        }
      }
    }

    vList1 ??= chosen.isNotEmpty
        ? await CatalogDbService.instance.getVariantsForModel(chosen[0].id)
        : const [];
    vList2 ??= chosen.length > 1
        ? await CatalogDbService.instance.getVariantsForModel(chosen[1].id)
        : const [];

    if (!mounted) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(chosen);
      _variants1 = vList1!;
      _variants2 = vList2!;
      _selectedVariant1 =
          restoredV1 ?? (_variants1.isNotEmpty ? _variants1.first : null);
      _selectedVariant2 =
          restoredV2 ?? (_variants2.isNotEmpty ? _variants2.first : null);
      _selectedFuelFilter1 = null;
      _selectedFuelFilter2 = null;
      _selectedTransmissionFilter1 = restoredTx1;
      _selectedTransmissionFilter2 = restoredTx2;
      _loadingInitial = false;
    });
    if (widget.scrollToPopular) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _popularComparisonsKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Future<void> _pickVehicle(int slotIndex) async {
    final targetCategory = (_selected.isNotEmpty && slotIndex > 0)
        ? _selected[0].vehicleCategory
        : widget.category;
    final controller = TextEditingController();
    List<CatalogModel> results = await CatalogDbService.instance.searchModels(
      category: targetCategory,
      limit: 25,
    );

    if (!mounted) return;
    final picked = await showModalBottomSheet<CatalogModel>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search model to compare...',
                        border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
                      ),
                      onChanged: (q) async {
                        final list = await CatalogDbService.instance
                            .searchModels(
                          query: q,
                          category: targetCategory,
                          limit: 25,
                        );
                        setModalState(() => results = list);
                      },
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, idx) {
                        final m = results[idx];
                        return ListTile(
                          leading: SizedBox(
                            width: 56,
                            height: 40,
                            child: CachedNetworkImage(
                              imageUrl: m.cardImageUrl,
                              fit: BoxFit.contain,
                              errorWidget: (_, _, _) =>
                                  const Icon(Icons.directions_car),
                            ),
                          ),
                          title: Text(m.displayTitle),
                          subtitle: Text(m.formattedPrice),
                          onTap: () => Navigator.of(ctx).pop(m),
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

    if (picked != null && mounted) {
      final variants =
          await CatalogDbService.instance.getVariantsForModel(picked.id);
      if (!mounted) return;
      setState(() {
        if (slotIndex < _selected.length) {
          _selected[slotIndex] = picked;
        } else {
          _selected.add(picked);
        }
        if (slotIndex == 0) {
          _variants1 = variants;
          _selectedVariant1 = variants.isNotEmpty ? variants.first : null;
          _selectedFuelFilter1 = null;
          _selectedTransmissionFilter1 = null;
        } else {
          _variants2 = variants;
          _selectedVariant2 = variants.isNotEmpty ? variants.first : null;
          _selectedFuelFilter2 = null;
          _selectedTransmissionFilter2 = null;
        }
      });
      _saveComparisonState();
    }
  }

  String _normalizeFuelBucket(String rawFuel) {
    final lower = rawFuel.trim().toLowerCase();
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('electric') || lower == 'ev') return 'Electric';
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('diesel')) return 'Diesel';
    if (lower.contains('petrol')) return 'Petrol';
    return rawFuel.trim().isEmpty ? 'Petrol' : rawFuel.trim();
  }

  String _normalizeTransmissionBucket(String rawTransmission) {
    final lower = rawTransmission.trim().toLowerCase();
    if (lower.contains('manual') || lower == 'mt') return 'Manual';
    if (lower.contains('auto') ||
        lower.contains('amt') ||
        lower.contains('cvt') ||
        lower.contains('dct') ||
        lower.contains('ivt') ||
        lower.contains('dsg') ||
        lower.contains('torque converter') ||
        lower == 'at') {
      return 'Automatic';
    }
    return 'Manual';
  }

  Future<void> _pickVariant(int slotIndex) async {
    final variants = slotIndex == 0 ? _variants1 : _variants2;
    final current = slotIndex == 0 ? _selectedVariant1 : _selectedVariant2;
    final model = slotIndex < _selected.length ? _selected[slotIndex] : null;
    if (variants.isEmpty || model == null) return;

    const fuelOrder = ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'];
    final fuelSet = variants.map((v) => _normalizeFuelBucket(v.fuelType)).toSet();
    final fuelOptions = [
      ...fuelOrder.where(fuelSet.contains),
      ...fuelSet.where((f) => !fuelOrder.contains(f)),
    ];
    final txSet = variants
        .map((v) => _normalizeTransmissionBucket(v.transmission))
        .toSet();
    final showFuelChips = fuelOptions.length > 1;
    final showTxChips = txSet.contains('Manual') && txSet.contains('Automatic');

    final savedFuel =
        slotIndex == 0 ? _selectedFuelFilter1 : _selectedFuelFilter2;
    var selectedFuel = 'All';
    if (savedFuel != null &&
        (savedFuel == 'All' || fuelOptions.contains(savedFuel))) {
      selectedFuel = savedFuel;
    } else if (showFuelChips && current != null) {
      final currentBucket = _normalizeFuelBucket(current.fuelType);
      if (fuelOptions.contains(currentBucket)) {
        selectedFuel = currentBucket;
      }
    }
    final savedTx = slotIndex == 0
        ? _selectedTransmissionFilter1
        : _selectedTransmissionFilter2;
    var selectedTx = 'All';
    if (savedTx != null &&
        (savedTx == 'All' || txSet.contains(savedTx))) {
      selectedTx = savedTx;
    } else if (showTxChips && current != null) {
      final currentTx = _normalizeTransmissionBucket(current.transmission);
      if (txSet.contains(currentTx)) {
        selectedTx = currentTx;
      }
    }

    final picked = await showModalBottomSheet<CatalogVariant>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: StatefulBuilder(
            builder: (ctx, setModalState) {
              final filtered = variants.where((v) {
                final fOk = selectedFuel == 'All' ||
                    _normalizeFuelBucket(v.fuelType) == selectedFuel;
                final tOk = selectedTx == 'All' ||
                    _normalizeTransmissionBucket(v.transmission) == selectedTx;
                return fOk && tOk;
              }).toList();

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                      child: Text(
                        'Select ${model.displayTitle} Variant (${filtered.length})',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (showFuelChips)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          children: ['All', ...fuelOptions].map((fuel) {
                            final active = selectedFuel == fuel;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _VariantFilterChip(
                                label: fuel,
                                active: active,
                                onTap: () {
                                  if (slotIndex == 0) {
                                    _selectedFuelFilter1 = fuel;
                                  } else {
                                    _selectedFuelFilter2 = fuel;
                                  }
                                  setModalState(() => selectedFuel = fuel);
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    if (showTxChips)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Row(
                          children: const ['All', 'Manual', 'Automatic']
                              .map((tx) {
                            final active = selectedTx == tx;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _VariantFilterChip(
                                label: tx,
                                active: active,
                                onTap: () {
                                  if (slotIndex == 0) {
                                    _selectedTransmissionFilter1 = tx;
                                  } else {
                                    _selectedTransmissionFilter2 = tx;
                                  }
                                  setModalState(() => selectedTx = tx);
                                  _saveComparisonState();
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    const Divider(height: 1),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'No variants match this filter',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                color: Colors.grey.shade200,
                              ),
                              itemBuilder: (_, idx) {
                                final v = filtered[idx];
                                final isSelected = current?.id == v.id;
                                final badge = [
                                  v.fuelType,
                                  v.transmission,
                                  if (v.mileageDisplay != null &&
                                      v.mileageDisplay!.isNotEmpty)
                                    v.mileageDisplay!,
                                ].join(' • ');

                                return ListTile(
                                  title: Text(
                                    v.variantName,
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      '$badge\n${PriceFormatter.formatLakh(v.exShowroomPriceLakh)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade700,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                  isThreeLine: true,
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: Color(0xFF111827),
                                        )
                                      : null,
                                  onTap: () => Navigator.of(ctx).pop(v),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        if (slotIndex == 0) {
          _selectedVariant1 = picked;
        } else {
          _selectedVariant2 = picked;
        }
      });
      _saveComparisonState();
    }
  }

  String? _findSpecValue(CatalogVariant? variant, List<String> candidates) {
    if (variant == null) return null;
    final lowerCandidates = candidates.map((c) => c.toLowerCase()).toList();

    for (final section in variant.specifications.values) {
      if (section is Map) {
        for (final entry in section.entries) {
          final k = entry.key.toString().trim().toLowerCase();
          final v = entry.value?.toString().trim() ?? '';
          if (v.isEmpty || v == '-') continue;
          if (lowerCandidates.any((c) => k == c || k.contains(c))) {
            return v;
          }
        }
      }
    }
    for (final entry in variant.fullSpecifications.entries) {
      final k = entry.key.toString().trim().toLowerCase();
      final v = entry.value?.toString().trim() ?? '';
      if (v.isEmpty || v == '-') continue;
      if (lowerCandidates.any((c) => k == c || k.contains(c))) {
        return v;
      }
    }
    return null;
  }

  String _formatEngineAndPower(CatalogModel model, CatalogVariant? variant) {
    final disp = _findSpecValue(variant, ['displacement', 'engine']) ??
        (variant?.engineCc != null && variant!.engineCc! > 0
            ? '${variant.engineCc} cc'
            : model.engineSummary);
    final power = _findSpecValue(variant, ['max power', 'power']);
    final torque = _findSpecValue(variant, ['max torque', 'torque']);

    final parts = <String>[];
    if (disp != null && disp.isNotEmpty) parts.add(disp);
    if (power != null && power.isNotEmpty) parts.add(power);
    if (torque != null && torque.isNotEmpty) parts.add(torque);
    if (parts.length == 1 &&
        model.powerTorque != null &&
        model.powerTorque!.isNotEmpty) {
      parts.add(model.powerTorque!);
    }
    return parts.isEmpty ? '-' : parts.join(' • ');
  }

  _FeatureCellResult _matchFeature(
    CatalogVariant? variant,
    bool Function(String name, String value) matcher,
  ) {
    if (variant == null) return const _FeatureCellResult(status: null);
    for (final item in variant.includedFeatures) {
      final n = (item['name'] ?? '').toLowerCase();
      final v = (item['value'] ?? '').trim();
      final vLower = v.toLowerCase();
      if (matcher(n, vLower)) {
        final hasRichVal =
            v.isNotEmpty && vLower != 'yes' && vLower != 'true';
        return _FeatureCellResult(
          status: true,
          valueText: hasRichVal ? v : null,
        );
      }
    }
    for (final item in variant.missingFeatures) {
      final n = (item['name'] ?? '').toLowerCase();
      if (matcher(n, '')) {
        return const _FeatureCellResult(status: false);
      }
    }
    // Fallback: check specifications in case item is stored as a spec
    for (final section in variant.specifications.values) {
      if (section is Map) {
        for (final entry in section.entries) {
          final n = entry.key.toString().trim().toLowerCase();
          final v = entry.value?.toString().trim() ?? '';
          final vLower = v.toLowerCase();
          if (v.isEmpty || v == '-') continue;
          if (matcher(n, vLower)) {
            if (vLower == 'no' || vLower == 'false' || vLower == 'none') {
              return const _FeatureCellResult(status: false);
            }
            final hasRichVal = vLower != 'yes' && vLower != 'true';
            return _FeatureCellResult(
              status: true,
              valueText: hasRichVal ? v : null,
            );
          }
        }
      }
    }
    return const _FeatureCellResult(status: null);
  }

  void _swapSelected() {
    if (_selected.length < 2) return;
    setState(() {
      final tmpModel = _selected[0];
      _selected[0] = _selected[1];
      _selected[1] = tmpModel;

      final tmpVars = _variants1;
      _variants1 = _variants2;
      _variants2 = tmpVars;

      final tmpVar = _selectedVariant1;
      _selectedVariant1 = _selectedVariant2;
      _selectedVariant2 = tmpVar;

      final tmpFuel = _selectedFuelFilter1;
      _selectedFuelFilter1 = _selectedFuelFilter2;
      _selectedFuelFilter2 = tmpFuel;

      final tmpTrans = _selectedTransmissionFilter1;
      _selectedTransmissionFilter1 = _selectedTransmissionFilter2;
      _selectedTransmissionFilter2 = tmpTrans;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: TorqXBrandHeader(
        title: 'Compare Vehicles',
        showBackButton: widget.showBackButton,
        trailing: _selected.length >= 2
            ? IconButton(
                onPressed: _swapSelected,
                icon: const Icon(
                  Icons.swap_horiz_rounded,
                  color: Colors.white,
                ),
                tooltip: 'Swap vehicles',
              )
            : null,
      ),
      body: _loadingInitial
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Comparing vehicles...'),
            )
          : _selected.isEmpty
              ? const Center(child: Text('No vehicles available to compare.'))
              : ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: List.generate(2, (idx) {
                        final model =
                            idx < _selected.length ? _selected[idx] : null;
                        final variant =
                            idx == 0 ? _selectedVariant1 : _selectedVariant2;
                        final variants = idx == 0 ? _variants1 : _variants2;

                        return Expanded(
                          child: Card(
                            elevation: 0,
                            color: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            margin: EdgeInsets.only(
                              right: idx == 0 ? 6 : 0,
                              left: idx == 1 ? 6 : 0,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: model == null
                                  ? InkWell(
                                      onTap: () => _pickVehicle(idx),
                                      borderRadius: BorderRadius.circular(10),
                                      child: const Padding(
                                        padding:
                                            EdgeInsets.symmetric(vertical: 20),
                                        child: Column(
                                          children: [
                                            Icon(Icons.add_circle_outline,
                                                size: 32),
                                            SizedBox(height: 6),
                                            Text('Add Vehicle'),
                                          ],
                                        ),
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        InkWell(
                                          onTap: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    ModelDetailScreen(
                                                  slug: model.slug,
                                                  initialModel: model,
                                                  initialVariantId: variant?.id,
                                                  initialVariantName:
                                                      variant?.variantName,
                                                ),
                                              ),
                                            );
                                          },
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: Column(
                                            children: [
                                              SizedBox(
                                                height: 75,
                                                child: CachedNetworkImage(
                                                  imageUrl: model.cardImageUrl,
                                                  fit: BoxFit.contain,
                                                  errorWidget: (_, _, _) =>
                                                      const Icon(
                                                          Icons.directions_car),
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                model.displayTitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        InkWell(
                                          onTap: () => _pickVehicle(idx),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            child: Text(
                                              'Change Model',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (variants.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          InkWell(
                                            onTap: () => _pickVariant(idx),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Container(
                                              width: double.infinity,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF8FAFC),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: Colors.grey.shade300,
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      variant?.variantName ??
                                                          'Select Variant',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            Color(0xFF0F172A),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  const Icon(
                                                    Icons.keyboard_arrow_down,
                                                    size: 16,
                                                    color: Color(0xFF475569),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    if (_selected.length >= 2) ...[
                      ..._buildCoreSpecRows(),
                      if (_hasAnyFeatureChecklist()) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Key Highlights',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            Text(
                              'Show Differences Only',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Switch.adaptive(
                              value: _showDifferencesOnly,
                              onChanged: (val) =>
                                  setState(() => _showDifferencesOnly = val),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ..._buildKeyHighlightRows(),
                        const SizedBox(height: 12),
                        const Text(
                          'Categorized Full Features',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._buildCategorizedAccordions(),
                      ],
                    ],
                    if (_popularPairs.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _buildPopularComparisonsSection(),
                    ],
                  ],
                ),
    );
  }

  Widget _buildPopularComparisonsSection() {
    final isBike = (_selected.isNotEmpty
            ? _selected.first.vehicleCategory
            : widget.category) ==
        'bike';
    return Column(
      key: _popularComparisonsKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isBike ? 'POPULAR BIKE COMPARISONS' : 'POPULAR CAR COMPARISONS',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: Color(0xFF4B5563),
          ),
        ),
        const SizedBox(height: 10),
        ..._popularPairs.map((pair) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => _loadPair(pair),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(child: _buildPopularPairColumn(pair.left)),
                        Container(
                          width: 1,
                          height: 108,
                          color: const Color(0xFFE5E7EB),
                        ),
                        Expanded(child: _buildPopularPairColumn(pair.right)),
                      ],
                    ),
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFD1D5DB)),
                      ),
                      child: const Text(
                        'VS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF374151),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPopularPairColumn(CatalogModel m) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 64,
            width: double.infinity,
            child: CachedNetworkImage(
              imageUrl: m.cardImageUrl,
              fit: BoxFit.contain,
              errorWidget: (_, _, _) => Icon(
                m.vehicleCategory == 'bike'
                    ? Icons.two_wheeler_rounded
                    : Icons.directions_car_rounded,
                size: 32,
                color: Colors.grey.shade400,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            m.brand,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF6B7280),
            ),
          ),
          Text(
            m.modelName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Flexible(
                child: Text(
                  PriceFormatter.formatLakh(m.startingPriceLakh),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Text(
                'onwards',
                style: TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool _isEmptyCompareVal(String val) {
    final t = val.trim().toLowerCase();
    return t.isEmpty ||
        t == '-' ||
        t == 'n/a' ||
        t == 'na' ||
        t == '0' ||
        t == 'price n/a' ||
        t == 'price tba';
  }

  bool _hasAnyFeatureChecklist() {
    final v1 = _selectedVariant1;
    final v2 = _selectedVariant2;
    return (v1?.includedFeatures.isNotEmpty ?? false) ||
        (v2?.includedFeatures.isNotEmpty ?? false) ||
        (v1?.missingFeatures.isNotEmpty ?? false) ||
        (v2?.missingFeatures.isNotEmpty ?? false);
  }

  List<Widget> _buildCoreSpecRows() {
    final m1 = _selected[0];
    final m2 = _selected[1];
    final v1 = _selectedVariant1;
    final v2 = _selectedVariant2;

    final mileage1 = _findSpecValue(v1, ['mileage (arai)', 'mileage']) ??
        (v1?.mileageDisplay?.isNotEmpty == true
            ? v1!.mileageDisplay!
            : (m1.bestMileageDisplay ?? '-'));
    final mileage2 = _findSpecValue(v2, ['mileage (arai)', 'mileage']) ??
        (v2?.mileageDisplay?.isNotEmpty == true
            ? v2!.mileageDisplay!
            : (m2.bestMileageDisplay ?? '-'));

    final boot1 = _findSpecValue(v1, ['boot space', 'bootspace']) ??
        (m1.bootSpaceLitres != null ? '${m1.bootSpaceLitres} Litres' : null);
    final boot2 = _findSpecValue(v2, ['boot space', 'bootspace']) ??
        (m2.bootSpaceLitres != null ? '${m2.bootSpaceLitres} Litres' : null);

    final gc1 = _findSpecValue(v1, ['ground clearance']);
    final gc2 = _findSpecValue(v2, ['ground clearance']);

    final tank1 = _findSpecValue(v1, ['fuel tank capacity', 'tank capacity']);
    final tank2 = _findSpecValue(v2, ['fuel tank capacity', 'tank capacity']);

    final rows = <_CompareRow>[
      _CompareRow(
        label: 'Ex-Showroom Price',
        left: v1 != null
            ? PriceFormatter.formatLakh(v1.exShowroomPriceLakh)
            : m1.formattedPrice,
        right: v2 != null
            ? PriceFormatter.formatLakh(v2.exShowroomPriceLakh)
            : m2.formattedPrice,
        valueColor: const Color(0xFF0038A8),
        valueWeight: FontWeight.w700,
      ),
      _CompareRow(
        label: 'Est. On-Road ($_selectedStateCode)',
        left: m1.isDiscontinued
            ? 'Last recorded'
            : (v1 != null && v1.exShowroomPriceLakh > 0
                ? PriceFormatter.formatLakh(
                    OnRoadPriceService.instance
                        .calculateBreakdown(
                          exShowroomLakh: v1.exShowroomPriceLakh,
                          stateCode: _selectedStateCode,
                          vehicleCategory: m1.vehicleCategory,
                          fuelType: v1.fuelType,
                          engineCc: v1.engineCc,
                        )
                        .totalOnRoadLakh,
                  )
                : '-'),
        right: m2.isDiscontinued
            ? 'Last recorded'
            : (v2 != null && v2.exShowroomPriceLakh > 0
                ? PriceFormatter.formatLakh(
                    OnRoadPriceService.instance
                        .calculateBreakdown(
                          exShowroomLakh: v2.exShowroomPriceLakh,
                          stateCode: _selectedStateCode,
                          vehicleCategory: m2.vehicleCategory,
                          fuelType: v2.fuelType,
                          engineCc: v2.engineCc,
                        )
                        .totalOnRoadLakh,
                  )
                : '-'),
        valueColor: const Color(0xFF059669),
        valueWeight: FontWeight.w800,
        pillHighlight: true,
      ),
      _CompareRow(
        label: 'Fuel & Transmission',
        left: v1 != null
            ? '${v1.fuelType} • ${v1.transmission}'
            : m1.fuelTypes.join(', '),
        right: v2 != null
            ? '${v2.fuelType} • ${v2.transmission}'
            : m2.fuelTypes.join(', '),
      ),
      _CompareRow(
        label: 'Mileage (ARAI)',
        left: mileage1,
        right: mileage2,
      ),
      _CompareRow(
        label: 'Engine & Power',
        left: _formatEngineAndPower(m1, v1),
        right: _formatEngineAndPower(m2, v2),
      ),
      _CompareRow(
        label: 'Seating & Body Type',
        left:
            '${m1.seatingCapacity} Seater${m1.bodyType != null && m1.bodyType!.isNotEmpty ? ' • ${m1.bodyType}' : ''}',
        right:
            '${m2.seatingCapacity} Seater${m2.bodyType != null && m2.bodyType!.isNotEmpty ? ' • ${m2.bodyType}' : ''}',
      ),
      if (boot1 != null || boot2 != null)
        _CompareRow(
          label: 'Boot Space',
          left: boot1 ?? '-',
          right: boot2 ?? '-',
        ),
      if (gc1 != null || gc2 != null)
        _CompareRow(
          label: 'Ground Clearance',
          left: gc1 ?? '-',
          right: gc2 ?? '-',
        ),
      if (tank1 != null || tank2 != null)
        _CompareRow(
          label: 'Fuel Tank Capacity',
          left: tank1 ?? '-',
          right: tank2 ?? '-',
        ),
    ];

    return rows
        .where((r) => !(_isEmptyCompareVal(r.left) && _isEmptyCompareVal(r.right)))
        .toList();
  }

  List<Widget> _buildKeyHighlightRows() {
    final checks =
        <({String label, bool Function(String name, String value) match})>[
      (
        label: 'Sunroof / Moonroof',
        match: (n, _) => n.contains('sunroof') || n.contains('moonroof'),
      ),
      (
        label: 'Touchscreen Infotainment',
        match: (n, v) =>
            n.contains('touchscreen') ||
            (n.contains('infotainment') &&
                (v.isEmpty || v.contains('touch'))) ||
            (n.contains('display') && !n.contains('instrument')),
      ),
      (
        label: 'Apple CarPlay / Android Auto',
        match: (n, v) =>
            n.contains('carplay') ||
            n.contains('android auto') ||
            v.contains('carplay') ||
            v.contains('android auto'),
      ),
      (
        label: '360° / Reverse Camera',
        match: (n, v) =>
            n.contains('360') ||
            n.contains('reverse camera') ||
            n.contains('rear camera') ||
            (n.contains('parking assist') &&
                (v.contains('camera') || v.contains('360'))),
      ),
      (
        label: 'Cruise Control',
        match: (n, _) => n.contains('cruise control'),
      ),
      (
        label: 'Automatic Climate Control',
        match: (n, v) =>
            n.contains('climate control') ||
            (n.contains('air conditioner') && v.contains('automatic')),
      ),
      (
        label: 'Rear AC Vents',
        match: (n, v) =>
            n.contains('rear ac') ||
            n.contains('second row ac') ||
            (n.contains('air conditioner') &&
                (v.contains('second row') || v.contains('rear'))),
      ),
      (
        label: 'Push Button Start / Keyless',
        match: (n, _) =>
            n.contains('button start') || n.contains('keyless'),
      ),
      (
        label: 'Steering-Mounted Controls',
        match: (n, _) =>
            n.contains('steering') &&
            (n.contains('control') || n.contains('audio')),
      ),
      (
        label: 'Alloy Wheels',
        match: (n, v) =>
            n.contains('alloy') || (n.contains('wheel') && v.contains('alloy')),
      ),
      (
        label: 'LED Headlamps / DRLs',
        match: (n, v) =>
            ((n.contains('headlamp') || n.contains('headlight')) &&
                v.contains('led')) ||
            n.contains('daytime running') ||
            n.contains('drl'),
      ),
      (
        label: 'Airbags',
        match: (n, _) => n.contains('airbag'),
      ),
      (
        label: 'ABS with EBD',
        match: (n, _) =>
            n.contains('anti-lock braking') ||
            n.contains('abs') ||
            n.contains('ebd'),
      ),
      (
        label: 'Electronic Stability Control (ESC)',
        match: (n, _) =>
            n.contains('electronic stability') ||
            n.contains('esp') ||
            n.contains('esc'),
      ),
      (
        label: 'Hill Hold Assist',
        match: (n, _) => n.contains('hill hold') || n.contains('hill assist'),
      ),
      (
        label: 'Tyre Pressure Monitoring (TPMS)',
        match: (n, _) =>
            n.contains('tyre pressure') ||
            n.contains('tire pressure') ||
            n.contains('tpms'),
      ),
    ];

    final rows = <Widget>[];
    for (final c in checks) {
      final left = _matchFeature(_selectedVariant1, c.match);
      final right = _matchFeature(_selectedVariant2, c.match);
      if (_showDifferencesOnly && left == right) continue;
      rows.add(
        _FeatureCompareRow(
          label: c.label,
          left: left,
          right: right,
        ),
      );
    }
    if (rows.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Both variants share identical key highlights.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
        ),
      ];
    }
    return rows;
  }

  List<Widget> _buildCategorizedAccordions() {
    final v1 = _selectedVariant1;
    final v2 = _selectedVariant2;
    if (v1 == null && v2 == null) {
      return [
        Text(
          'Select variants to view full feature comparison.',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
        ),
      ];
    }

    // Build category -> featureName -> (leftResult, rightResult)
    final map = <String, Map<String, ({_FeatureCellResult l, _FeatureCellResult r})>>{};

    void ingest(CatalogVariant? v, bool isLeft) {
      if (v == null) return;
      for (final item in v.includedFeatures) {
        final cat = item['category'] ?? 'Features';
        final name = item['name'] ?? '';
        if (name.isEmpty) continue;
        final val = (item['value'] ?? '').trim();
        final res = _FeatureCellResult(
          status: true,
          valueText: (val.isNotEmpty &&
                  val.toLowerCase() != 'yes' &&
                  val.toLowerCase() != 'true')
              ? val
              : null,
        );
        final catMap = map.putIfAbsent(cat, () => {});
        final prev = catMap[name] ??
            const (
              l: _FeatureCellResult(status: null),
              r: _FeatureCellResult(status: null),
            );
        catMap[name] = isLeft ? (l: res, r: prev.r) : (l: prev.l, r: res);
      }
      for (final item in v.missingFeatures) {
        final cat = item['category'] ?? 'Features';
        final name = item['name'] ?? '';
        if (name.isEmpty) continue;
        const res = _FeatureCellResult(status: false);
        final catMap = map.putIfAbsent(cat, () => {});
        final prev = catMap[name] ??
            const (
              l: _FeatureCellResult(status: null),
              r: _FeatureCellResult(status: null),
            );
        catMap[name] = isLeft ? (l: res, r: prev.r) : (l: prev.l, r: res);
      }
    }

    ingest(v1, true);
    ingest(v2, false);

    const priorityOrder = [
      'Safety',
      'Comfort & Convenience',
      'Entertainment, Information & Communication',
      'Infotainment',
      'Exterior',
      'Lighting',
      'Instrumentation',
    ];

    final categories = map.keys.toList()
      ..sort((a, b) {
        final ia = priorityOrder.indexWhere(
            (p) => a.toLowerCase().contains(p.toLowerCase()));
        final ib = priorityOrder.indexWhere(
            (p) => b.toLowerCase().contains(p.toLowerCase()));
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });

    final accordions = <Widget>[];
    for (final cat in categories) {
      final entries = map[cat]!.entries.where((e) {
        if (!_showDifferencesOnly) return true;
        return e.value.l != e.value.r;
      }).toList();

      if (entries.isEmpty) continue;

      accordions.add(
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              title: Text(
                '$cat (${entries.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: Color(0xFF0F172A),
                ),
              ),
              children: entries
                  .map(
                    (e) => _FeatureCompareRow(
                      label: e.key,
                      left: e.value.l,
                      right: e.value.r,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      );
    }

    if (accordions.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'No differing features across categories.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
        ),
      ];
    }
    return accordions;
  }
}

class _VariantFilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _VariantFilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0038A8) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: active
              ? null
              : Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : const Color(0xFF334155),
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _FeatureCellResult {
  final bool? status;
  final String? valueText;

  const _FeatureCellResult({required this.status, this.valueText});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _FeatureCellResult &&
          status == other.status &&
          valueText == other.valueText;

  @override
  int get hashCode => Object.hash(status, valueText);
}

class _CompareRow extends StatelessWidget {
  final String label;
  final String left;
  final String right;
  final Color? valueColor;
  final FontWeight? valueWeight;
  final bool pillHighlight;

  const _CompareRow({
    required this.label,
    required this.left,
    required this.right,
    this.valueColor,
    this.valueWeight,
    this.pillHighlight = false,
  });

  Widget _buildValue(String text) {
    final style = TextStyle(
      fontWeight: valueWeight ?? FontWeight.w600,
      fontSize: 12.5,
      color: valueColor ?? const Color(0xFF0F172A),
    );
    if (!pillHighlight || text == '-') {
      return Text(text, textAlign: TextAlign.center, style: style);
    }
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, textAlign: TextAlign.center, style: style),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
          Expanded(flex: 3, child: _buildValue(left)),
          Expanded(flex: 3, child: _buildValue(right)),
        ],
      ),
    );
  }
}

class _FeatureCompareRow extends StatelessWidget {
  final String label;
  final _FeatureCellResult left;
  final _FeatureCellResult right;

  const _FeatureCompareRow({
    required this.label,
    required this.left,
    required this.right,
  });

  Widget _badge(_FeatureCellResult cell) {
    if (cell.status == true) {
      if (cell.valueText != null && cell.valueText!.isNotEmpty) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFF16A34A),
              size: 16,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                cell.valueText!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        );
      }
      return const Icon(
        Icons.check_circle_rounded,
        color: Color(0xFF16A34A),
        size: 19,
      );
    }
    if (cell.status == false) {
      return Icon(
        Icons.cancel_rounded,
        color: const Color(0xFFE11D48).withValues(alpha: 0.8),
        size: 19,
      );
    }
    return Text(
      '-',
      style: TextStyle(
        color: Colors.grey.shade500,
        fontWeight: FontWeight.w700,
        fontSize: 14,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey.shade800,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Center(child: _badge(left)),
          ),
          Expanded(
            flex: 3,
            child: Center(child: _badge(right)),
          ),
        ],
      ),
    );
  }
}
