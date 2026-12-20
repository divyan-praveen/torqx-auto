import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../services/catalog_db_service.dart';
import '../services/on_road_price_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'model_detail_screen.dart';
import 'vehicle_filter_screen.dart';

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
  String _stateCode = 'KA';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _criteria = widget.initialCriteria;
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final stateCode = await OnRoadPriceService.instance.detectUserStateOnce();
    if (!mounted) return;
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
    final applied = await Navigator.of(context).push<VehicleFilterCriteria>(
      MaterialPageRoute(
        builder: (_) => VehicleFilterScreen(
          initialCriteria: _criteria,
          returnResultOnApply: true,
        ),
      ),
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
    for (final bt in _criteria.effectiveBodyTypes) {
      chips.add((
        label: bt,
        onRemove: () {
          final next = Set<String>.from(_criteria.effectiveBodyTypes)..remove(bt);
          _criteria = _criteria.copyWith(bodyStyle: null, bodyTypes: next);
          _loadMatches();
        },
      ));
    }
    for (final f in _criteria.effectiveFuels) {
      chips.add((
        label: f,
        onRemove: () {
          final next = Set<String>.from(_criteria.effectiveFuels)..remove(f);
          _criteria = _criteria.copyWith(fuel: null, fuels: next);
          _loadMatches();
        },
      ));
    }
    for (final t in _criteria.effectiveTransmissions) {
      chips.add((
        label: t,
        onRemove: () {
          final next = Set<String>.from(_criteria.effectiveTransmissions)
            ..remove(t);
          _criteria = _criteria.copyWith(
            transmission: null,
            transmissions: next,
          );
          _loadMatches();
        },
      ));
    }
    for (final eng in _criteria.engineBrackets) {
      chips.add((
        label: eng,
        onRemove: () {
          final next = Set<String>.from(_criteria.engineBrackets)..remove(eng);
          _criteria = _criteria.copyWith(engineBrackets: next);
          _loadMatches();
        },
      ));
    }
    for (final ev in _criteria.evRanges) {
      chips.add((
        label: 'EV $ev',
        onRemove: () {
          final next = Set<String>.from(_criteria.evRanges)..remove(ev);
          _criteria = _criteria.copyWith(evRanges: next);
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
      (label: 'Budget', active: _criteria.hasBudgetFilter),
      (label: 'Body Style', active: _criteria.effectiveBodyTypes.isNotEmpty),
      (label: 'Fuel', active: _criteria.effectiveFuels.isNotEmpty),
      (
        label: 'Transmission',
        active: _criteria.effectiveTransmissions.isNotEmpty,
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: TorqXBrandHeader(
        title: 'Filtered Vehicles',
        showBackButton: true,
        trailing: PopupMenuButton<_VehicleSortOption>(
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
                          color: Color(0xFF0038A8),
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort_rounded, size: 16, color: Colors.white),
                SizedBox(width: 4),
                Text(
                  'Sort',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
            child: Text(
              isBike
                  ? 'Matching Bikes (${_matches.length})'
                  : 'Matching Cars (${_matches.length})',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
          ),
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
                            ? const Color(0xFF0038A8)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: filterCount > 0
                            ? null
                            : Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 15,
                            color: filterCount > 0
                                ? Colors.white
                                : const Color(0xFF374151),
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
                                  : const Color(0xFF374151),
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
                                color: const Color(0xFF111827),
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
                ? const Center(
                    child: TorqxMuscleCarLoader(
                      message: 'Searching vehicles...',
                    ),
                  )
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
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        itemCount: _matches.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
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
                    child: TorqxMuscleCarLoader(
                      compact: true,
                      height: 32,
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
                    if (exShowroomLakh > 0) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${PriceFormatter.formatLakh(exShowroomLakh)} Ex-Showroom',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ],
                    if (exShowroomLakh > 0 && breakdown.totalOnRoadLakh > 0) ...[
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
                                  ? const Color(0xFF111827)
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
