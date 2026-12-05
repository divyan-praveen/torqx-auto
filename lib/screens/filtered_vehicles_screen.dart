import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../services/catalog_db_service.dart';
import '../services/on_road_price_service.dart';
import '../utils/price_formatter.dart';
import 'model_detail_screen.dart';

enum _VehicleSortOption {
  priceLowToHigh('Price: Low to High'),
  priceHighToLow('Price: High to Low'),
  bestMileage('Best Mileage');

  final String label;
  const _VehicleSortOption(this.label);
}

class FilteredVehiclesScreen extends StatefulWidget {
  final VehicleFilterCriteria initialCriteria;

  const FilteredVehiclesScreen({
    super.key,
    required this.initialCriteria,
  });

  @override
  State<FilteredVehiclesScreen> createState() => _FilteredVehiclesScreenState();
}

class _FilteredVehiclesScreenState extends State<FilteredVehiclesScreen> {
  late VehicleFilterCriteria _criteria;
  _VehicleSortOption _sort = _VehicleSortOption.priceLowToHigh;
  List<FilteredVehicleMatch> _matches = const [];
  List<String> _availableBrands = const [];
  String _stateCode = 'KA';
  bool _hasBikeCng = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _criteria = widget.initialCriteria;
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final brands = await CatalogDbService.instance
        .getAvailableBrands(category: _criteria.category);
    final hasBikeCng = _criteria.category == 'bike'
        ? await CatalogDbService.instance.hasBikeFuel('CNG')
        : false;
    final stateCode = await OnRoadPriceService.instance.detectUserStateOnce();
    if (!mounted) return;
    _availableBrands = brands;
    _hasBikeCng = hasBikeCng;
    _stateCode = stateCode;
    await _loadMatches();
  }

  Future<void> _loadMatches() async {
    setState(() => _loading = true);
    final raw =
        await CatalogDbService.instance.filterVehiclesWithFeatures(_criteria);
    if (!mounted) return;
    setState(() {
      _matches = _applySort(raw, _sort);
      _loading = false;
    });
  }

  double _extractMileageNumeric(String? display) {
    if (display == null || display.trim().isEmpty) return -1;
    final match = RegExp(r'[\d.]+').firstMatch(display);
    if (match == null) return -1;
    return double.tryParse(match.group(0)!) ?? -1;
  }

  double _effectiveExShowroom(FilteredVehicleMatch m) {
    final v = m.bestMatchingVariant;
    if (v != null && v.exShowroomPriceLakh > 0) return v.exShowroomPriceLakh;
    return m.model.startingPriceLakh;
  }

  List<FilteredVehicleMatch> _applySort(
    List<FilteredVehicleMatch> input,
    _VehicleSortOption sort,
  ) {
    final list = List<FilteredVehicleMatch>.from(input);
    switch (sort) {
      case _VehicleSortOption.priceLowToHigh:
        list.sort((a, b) {
          final ea = _effectiveExShowroom(a);
          final eb = _effectiveExShowroom(b);
          final pa = ea > 0 ? ea : 99999.0;
          final pb = eb > 0 ? eb : 99999.0;
          return pa.compareTo(pb);
        });
      case _VehicleSortOption.priceHighToLow:
        list.sort(
          (a, b) => _effectiveExShowroom(b).compareTo(_effectiveExShowroom(a)),
        );
      case _VehicleSortOption.bestMileage:
        list.sort((a, b) {
          final ma = _extractMileageNumeric(a.model.bestMileageDisplay);
          final mb = _extractMileageNumeric(b.model.bestMileageDisplay);
          return mb.compareTo(ma);
        });
    }
    return list;
  }

  Future<void> _openFilterSheet() async {
    final isCars = _criteria.category != 'bike';
    var draft = _criteria;
    int liveCount = _matches.length;
    bool counting = false;

    const carBudgets = <({String label, double min, double max})>[
      (label: 'Under ₹6L', min: 0.0, max: 6.0),
      (label: '₹6L – ₹10L', min: 6.0, max: 10.0),
      (label: '₹10L – ₹15L', min: 10.0, max: 15.0),
      (label: '₹15L – ₹25L', min: 15.0, max: 25.0),
      (label: 'Above ₹25L', min: 25.0, max: 9999.0),
    ];
    const bikeBudgets = <({String label, double min, double max})>[
      (label: 'Under ₹80K', min: 0.0, max: 0.8),
      (label: '₹80K – ₹1.2L', min: 0.8, max: 1.2),
      (label: '₹1.2L – ₹2L', min: 1.2, max: 2.0),
      (label: '₹2L – ₹4L', min: 2.0, max: 4.0),
      (label: 'Above ₹4L', min: 4.0, max: 9999.0),
    ];

    final budgets = isCars ? carBudgets : bikeBudgets;
    final bodyStyles = isCars
        ? const ['SUV', 'Hatchback', 'Sedan', 'MUV']
        : const ['Scooter', 'Commuter', 'Sports', 'Cruiser', 'Adventure'];
    final fuels = isCars
        ? const ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid']
        : <String>['Petrol', 'Electric', if (_hasBikeCng) 'CNG'];
    final featureOptions = isCars
        ? CatalogDbService.carFeatureKeywords.keys.toList()
        : CatalogDbService.bikeFeatureKeywords.keys.toList();
    const transmissions = ['Manual', 'Automatic'];

    final applied = await showModalBottomSheet<VehicleFilterCriteria>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            Future<void> updateDraft(VehicleFilterCriteria next) async {
              setModalState(() {
                draft = next;
                counting = true;
              });
              final c =
                  await CatalogDbService.instance.countFilteredVehicles(next);
              if (!sheetContext.mounted) return;
              setModalState(() {
                liveCount = c;
                counting = false;
              });
            }

            Widget pill({
              required String label,
              required bool active,
              required VoidCallback onTap,
            }) {
              return GestureDetector(
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? const Color(0xFF18181B)
                        : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: active ? Colors.white : const Color(0xFF374151),
                    ),
                  ),
                ),
              );
            }

            Widget sectionHeader(String title, {String? trailing}) {
              return Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    if (trailing != null)
                      Text(
                        trailing,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                  ],
                ),
              );
            }

            return DraggableScrollableSheet(
              initialChildSize: 0.84,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) {
                return SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Filter Vehicles',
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
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_availableBrands.isNotEmpty) ...[
                                sectionHeader(
                                  'By Brand',
                                  trailing: draft.brands.isNotEmpty
                                      ? '${draft.brands.length} selected'
                                      : 'Multi-select',
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _availableBrands.map((brand) {
                                    final active = draft.brands.contains(brand);
                                    return pill(
                                      label: brand,
                                      active: active,
                                      onTap: () {
                                        final next =
                                            Set<String>.from(draft.brands);
                                        if (active) {
                                          next.remove(brand);
                                        } else {
                                          next.add(brand);
                                        }
                                        updateDraft(
                                          draft.copyWith(brands: next),
                                        );
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                              sectionHeader(
                                'Features',
                                trailing: draft.features.isNotEmpty
                                    ? '${draft.features.length} selected'
                                    : 'Multi-select',
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: featureOptions.map((feat) {
                                  final active = draft.features.contains(feat);
                                  return pill(
                                    label: feat,
                                    active: active,
                                    onTap: () {
                                      final next =
                                          Set<String>.from(draft.features);
                                      if (active) {
                                        next.remove(feat);
                                      } else {
                                        next.add(feat);
                                      }
                                      updateDraft(
                                        draft.copyWith(features: next),
                                      );
                                    },
                                  );
                                }).toList(),
                              ),
                              sectionHeader('Budget'),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: budgets.map((b) {
                                  final active = draft.budgetLabel == b.label;
                                  return pill(
                                    label: b.label,
                                    active: active,
                                    onTap: () {
                                      updateDraft(
                                        active
                                            ? draft.copyWith(clearBudget: true)
                                            : draft.copyWith(
                                                budgetLabel: b.label,
                                                minBudgetLakh: b.min,
                                                maxBudgetLakh: b.max,
                                              ),
                                      );
                                    },
                                  );
                                }).toList(),
                              ),
                              sectionHeader('Body Style'),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: bodyStyles.map((bs) {
                                  final active = draft.bodyStyle == bs;
                                  return pill(
                                    label: bs,
                                    active: active,
                                    onTap: () {
                                      updateDraft(
                                        active
                                            ? draft.copyWith(
                                                clearBodyStyle: true,
                                              )
                                            : draft.copyWith(bodyStyle: bs),
                                      );
                                    },
                                  );
                                }).toList(),
                              ),
                              sectionHeader('Fuel Type'),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: fuels.map((f) {
                                  final active = draft.fuel == f;
                                  return pill(
                                    label: f,
                                    active: active,
                                    onTap: () {
                                      updateDraft(
                                        active
                                            ? draft.copyWith(clearFuel: true)
                                            : draft.copyWith(fuel: f),
                                      );
                                    },
                                  );
                                }).toList(),
                              ),
                              sectionHeader('Transmission'),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: transmissions.map((tx) {
                                  final active = draft.transmission == tx;
                                  return pill(
                                    label: tx,
                                    active: active,
                                    onTap: () {
                                      updateDraft(
                                        active
                                            ? draft.copyWith(
                                                clearTransmission: true,
                                              )
                                            : draft.copyWith(transmission: tx),
                                      );
                                    },
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                        child: Row(
                          children: [
                            TextButton(
                              onPressed: () {
                                updateDraft(
                                  VehicleFilterCriteria(
                                    category: draft.category,
                                  ),
                                );
                              },
                              child: const Text(
                                'Reset All',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  Navigator.of(sheetContext).pop(draft);
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF18181B),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(
                                  counting
                                      ? 'Counting...'
                                      : 'Show $liveCount ${isCars ? 'Cars' : 'Bikes'}',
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
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );

    if (applied != null && mounted) {
      _criteria = applied;
      await _loadMatches();
    }
  }

  List<({String label, VoidCallback onRemove})> _activeFilterChips() {
    final chips = <({String label, VoidCallback onRemove})>[];
    for (final brand in _criteria.brands) {
      chips.add((
        label: brand,
        onRemove: () {
          final next = Set<String>.from(_criteria.brands)..remove(brand);
          _criteria = _criteria.copyWith(brands: next);
          _loadMatches();
        },
      ));
    }
    for (final feat in _criteria.features) {
      chips.add((
        label: feat,
        onRemove: () {
          final next = Set<String>.from(_criteria.features)..remove(feat);
          _criteria = _criteria.copyWith(features: next);
          _loadMatches();
        },
      ));
    }
    if (_criteria.budgetLabel != null) {
      chips.add((
        label: _criteria.budgetLabel!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearBudget: true);
          _loadMatches();
        },
      ));
    }
    if (_criteria.bodyStyle != null) {
      chips.add((
        label: _criteria.bodyStyle!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearBodyStyle: true);
          _loadMatches();
        },
      ));
    }
    if (_criteria.fuel != null) {
      chips.add((
        label: _criteria.fuel!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearFuel: true);
          _loadMatches();
        },
      ));
    }
    if (_criteria.transmission != null) {
      chips.add((
        label: _criteria.transmission!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearTransmission: true);
          _loadMatches();
        },
      ));
    }
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    final isBike = _criteria.category == 'bike';
    final chips = _activeFilterChips();
    final filterCount = _criteria.activeFilterCount;

    final quickChips = <({String label, bool active})>[
      (label: 'Brand', active: _criteria.brands.isNotEmpty),
      (label: 'Features', active: _criteria.features.isNotEmpty),
      (label: 'Budget', active: _criteria.budgetLabel != null),
      (label: 'Body Style', active: _criteria.bodyStyle != null),
      (label: 'Fuel', active: _criteria.fuel != null),
      (label: 'Transmission', active: _criteria.transmission != null),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Text(
          isBike
              ? 'Matching Bikes (${_matches.length})'
              : 'Matching Cars (${_matches.length})',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
        actions: [
          PopupMenuButton<_VehicleSortOption>(
            initialValue: _sort,
            onSelected: (opt) {
              setState(() {
                _sort = opt;
                _matches = _applySort(_matches, opt);
              });
            },
            itemBuilder: (_) => _VehicleSortOption.values
                .map(
                  (opt) => PopupMenuItem<_VehicleSortOption>(
                    value: opt,
                    child: Row(
                      children: [
                        if (opt == _sort)
                          const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Color(0xFF18181B),
                          )
                        else
                          const SizedBox(width: 16),
                        const SizedBox(width: 8),
                        Text(
                          opt.label,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sort_rounded, size: 16, color: Color(0xFF111827)),
                  SizedBox(width: 4),
                  Text(
                    'Sort',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _openFilterSheet,
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: filterCount > 0
                            ? const Color(0xFF18181B)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 15,
                            color: filterCount > 0
                                ? Colors.white
                                : const Color(0xFF111827),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            filterCount > 0
                                ? 'Filters ($filterCount)'
                                : 'Filters',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: filterCount > 0
                                  ? Colors.white
                                  : const Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ...quickChips.map(
                    (qc) => GestureDetector(
                      onTap: _openFilterSheet,
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: qc.active
                              ? const Color(0xFFECFDF5)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: qc.active
                                ? const Color(0xFF059669)
                                : const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Text(
                          qc.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: qc.active
                                ? const Color(0xFF059669)
                                : const Color(0xFF374151),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (chips.isNotEmpty)
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: chips
                      .map(
                        (c) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: c.onRemove,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF18181B),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    c.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color: Colors.white70,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _matches.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isBike
                                    ? Icons.two_wheeler_rounded
                                    : Icons.directions_car_rounded,
                                size: 48,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No vehicles match these filters',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Try removing a filter chip or adjusting your selection.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _matches.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final match = _matches[index];
                          return _FilteredVehicleCard(
                            match: match,
                            criteria: _criteria,
                            stateCode: _stateCode,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ModelDetailScreen(
                                    slug: match.model.slug,
                                    initialModel: match.model,
                                    initialVariantId:
                                        match.bestMatchingVariant?.id,
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _FilteredVehicleCard extends StatelessWidget {
  final FilteredVehicleMatch match;
  final VehicleFilterCriteria criteria;
  final String stateCode;
  final VoidCallback onTap;

  const _FilteredVehicleCard({
    required this.match,
    required this.criteria,
    required this.stateCode,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final model = match.model;
    final bestVariant = match.bestMatchingVariant;
    final exShowroomLakh =
        (bestVariant != null && bestVariant.exShowroomPriceLakh > 0)
            ? bestVariant.exShowroomPriceLakh
            : model.startingPriceLakh;
    final activeFuel = bestVariant?.fuelType ??
        (match.distinctVariantFuels.isNotEmpty
            ? match.distinctVariantFuels.first
            : 'Petrol');
    final breakdown = OnRoadPriceService.instance.calculateBreakdown(
      exShowroomLakh: exShowroomLakh,
      stateCode: stateCode,
      vehicleCategory: model.vehicleCategory,
      fuelType: activeFuel,
      engineCc: bestVariant?.engineCc,
    );
    final hasVariantLevelFilter = criteria.fuel != null ||
        criteria.transmission != null ||
        criteria.features.isNotEmpty ||
        criteria.budgetLabel != null;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 112,
                height: 78,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: CachedNetworkImage(
                  imageUrl: model.cardImageUrl,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                  errorWidget: (_, _, _) => Icon(
                    model.vehicleCategory == 'bike'
                        ? Icons.two_wheeler_rounded
                        : Icons.directions_car_rounded,
                    size: 34,
                    color: Colors.grey.shade400,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    if (hasVariantLevelFilter && bestVariant != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Trim: ${bestVariant.variantName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF4B5563),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      '${PriceFormatter.formatLakh(exShowroomLakh)} Ex-Showroom',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0038A8),
                      ),
                    ),
                    if (breakdown.totalOnRoadLakh > 0) ...[
                      const SizedBox(height: 1),
                      Text(
                        'Est. On-Road (${breakdown.stateCode}): ${PriceFormatter.formatLakh(breakdown.totalOnRoadLakh)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ...match.matchedFeatures.map(
                          (feat) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '✓ $feat',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ),
                        ),
                        ...match.distinctVariantFuels.map((f) {
                          final isSelectedFuel = criteria.fuel == f;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isSelectedFuel
                                  ? const Color(0xFF18181B)
                                  : const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              f,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isSelectedFuel
                                    ? Colors.white
                                    : const Color(0xFF374151),
                              ),
                            ),
                          );
                        }),
                        if (model.bestMileageDisplay != null &&
                            model.bestMileageDisplay!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              model.bestMileageDisplay!,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (match.totalVariantCount > 0) ...[
                      const SizedBox(height: 5),
                      Text(
                        hasVariantLevelFilter
                            ? '${match.matchingVariantCount} matching of ${match.totalVariantCount} variants'
                            : '${match.totalVariantCount} variant${match.totalVariantCount == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Color(0xFF9CA3AF),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
