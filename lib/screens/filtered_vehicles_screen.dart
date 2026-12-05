import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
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
  List<CatalogModel> _models = const [];
  Map<int, int> _variantCounts = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _criteria = widget.initialCriteria;
    _loadModels();
  }

  Future<void> _loadModels() async {
    setState(() => _loading = true);
    final models = await CatalogDbService.instance.filterVehicles(_criteria);
    final counts = await CatalogDbService.instance
        .getVariantCountsForModels(models.map((m) => m.id).toList());
    if (!mounted) return;
    setState(() {
      _models = _applySort(models, _sort);
      _variantCounts = counts;
      _loading = false;
    });
  }

  double _extractMileageNumeric(String? display) {
    if (display == null || display.trim().isEmpty) return -1;
    final match = RegExp(r'[\d.]+').firstMatch(display);
    if (match == null) return -1;
    return double.tryParse(match.group(0)!) ?? -1;
  }

  List<CatalogModel> _applySort(
    List<CatalogModel> input,
    _VehicleSortOption sort,
  ) {
    final list = List<CatalogModel>.from(input);
    switch (sort) {
      case _VehicleSortOption.priceLowToHigh:
        list.sort((a, b) {
          final pa = a.startingPriceLakh > 0 ? a.startingPriceLakh : 99999.0;
          final pb = b.startingPriceLakh > 0 ? b.startingPriceLakh : 99999.0;
          return pa.compareTo(pb);
        });
      case _VehicleSortOption.priceHighToLow:
        list.sort((a, b) => b.startingPriceLakh.compareTo(a.startingPriceLakh));
      case _VehicleSortOption.bestMileage:
        list.sort((a, b) {
          final ma = _extractMileageNumeric(a.bestMileageDisplay);
          final mb = _extractMileageNumeric(b.bestMileageDisplay);
          return mb.compareTo(ma);
        });
    }
    return list;
  }

  List<({String label, VoidCallback onRemove})> _activeFilterChips() {
    final chips = <({String label, VoidCallback onRemove})>[];
    if (_criteria.budgetLabel != null) {
      chips.add((
        label: _criteria.budgetLabel!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearBudget: true);
          _loadModels();
        },
      ));
    }
    if (_criteria.bodyStyle != null) {
      chips.add((
        label: _criteria.bodyStyle!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearBodyStyle: true);
          _loadModels();
        },
      ));
    }
    if (_criteria.fuel != null) {
      chips.add((
        label: _criteria.fuel!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearFuel: true);
          _loadModels();
        },
      ));
    }
    if (_criteria.gearOrSpec != null) {
      chips.add((
        label: _criteria.gearOrSpec!,
        onRemove: () {
          _criteria = _criteria.copyWith(clearGearOrSpec: true);
          _loadModels();
        },
      ));
    }
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    final isBike = _criteria.category == 'bike';
    final chips = _activeFilterChips();

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Text(
          isBike
              ? 'Matching Bikes (${_models.length})'
              : 'Matching Cars (${_models.length})',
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
                _models = _applySort(_models, opt);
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
          if (chips.isNotEmpty)
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
                                vertical: 6,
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
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    Icons.close_rounded,
                                    size: 14,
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
                : _models.isEmpty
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
                                'Try removing one of the active filter chips above.',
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
                        itemCount: _models.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final m = _models[index];
                          final variantCount = _variantCounts[m.id] ?? 0;
                          return _FilteredVehicleCard(
                            model: m,
                            variantCount: variantCount,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ModelDetailScreen(
                                    slug: m.slug,
                                    initialModel: m,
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
  final CatalogModel model;
  final int variantCount;
  final VoidCallback onTap;

  const _FilteredVehicleCard({
    required this.model,
    required this.variantCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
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
                    const SizedBox(height: 3),
                    Text(
                      model.formattedPrice,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0038A8),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ...model.fuelTypes.take(2).map(
                              (f) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  f,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF374151),
                                  ),
                                ),
                              ),
                            ),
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
                    if (variantCount > 0) ...[
                      const SizedBox(height: 5),
                      Text(
                        '$variantCount variant${variantCount == 1 ? '' : 's'}',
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
