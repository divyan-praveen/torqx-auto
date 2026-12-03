import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';

class CompareScreen extends StatefulWidget {
  final String category;

  const CompareScreen({super.key, this.category = 'car'});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final List<CatalogModel> _selected = [];
  List<CatalogVariant> _variants1 = const [];
  List<CatalogVariant> _variants2 = const [];
  CatalogVariant? _selectedVariant1;
  CatalogVariant? _selectedVariant2;
  bool _loadingInitial = true;

  @override
  void initState() {
    super.initState();
    _loadDefaultComparison();
  }

  @override
  void didUpdateWidget(covariant CompareScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      setState(() => _loadingInitial = true);
      _loadDefaultComparison();
    }
  }

  Future<void> _loadDefaultComparison() async {
    final popular = await CatalogDbService.instance.searchModels(
      category: widget.category,
      limit: 2,
    );
    final vLists = await Future.wait(
      popular.map((m) => CatalogDbService.instance.getVariantsForModel(m.id)),
    );
    if (!mounted) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(popular);
      _variants1 = vLists.isNotEmpty ? vLists[0] : const [];
      _variants2 = vLists.length > 1 ? vLists[1] : const [];
      _selectedVariant1 = _variants1.isNotEmpty ? _variants1.first : null;
      _selectedVariant2 = _variants2.isNotEmpty ? _variants2.first : null;
      _loadingInitial = false;
    });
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
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search model to compare...',
                        border: OutlineInputBorder(),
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
        } else {
          _variants2 = variants;
          _selectedVariant2 = variants.isNotEmpty ? variants.first : null;
        }
      });
    }
  }

  Future<void> _pickVariant(int slotIndex) async {
    final variants = slotIndex == 0 ? _variants1 : _variants2;
    final current = slotIndex == 0 ? _selectedVariant1 : _selectedVariant2;
    final model = slotIndex < _selected.length ? _selected[slotIndex] : null;
    if (variants.isEmpty || model == null) return;

    final picked = await showModalBottomSheet<CatalogVariant>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.65,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Select ${model.displayTitle} Variant',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    itemCount: variants.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: Colors.grey.shade200),
                    itemBuilder: (_, idx) {
                      final v = variants[idx];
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
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            '$badge\nRs. ${v.exShowroomPriceLakh.toStringAsFixed(2)} Lakh',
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
                                color: Color(0xFF0038A8),
                              )
                            : null,
                        onTap: () => Navigator.of(ctx).pop(v),
                      );
                    },
                  ),
                ),
              ],
            ),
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
    }
  }

  String _formatEngineAndPower(CatalogModel model, CatalogVariant? variant) {
    final parts = <String>[];
    if (variant?.engineCc != null && variant!.engineCc! > 0) {
      parts.add('${variant.engineCc} cc');
    } else if (model.engineSummary != null && model.engineSummary!.isNotEmpty) {
      parts.add(model.engineSummary!);
    }

    String? power;
    if (variant != null) {
      for (final section in variant.specifications.values) {
        if (section is Map) {
          for (final entry in section.entries) {
            final k = entry.key.toString().toLowerCase();
            if (k == 'max power' || k == 'power' || k == 'power / torque') {
              final val = entry.value?.toString().trim() ?? '';
              if (val.isNotEmpty) {
                power = val;
                break;
              }
            }
          }
        }
        if (power != null) break;
      }
    }
    power ??= model.powerTorque;
    if (power != null && power.isNotEmpty && !parts.contains(power)) {
      parts.add(power);
    }
    return parts.isEmpty ? '-' : parts.join(' • ');
  }

  bool? _hasFeature(
    CatalogVariant? variant,
    bool Function(String name, String value) matcher,
  ) {
    if (variant == null) return null;
    for (final item in variant.includedFeatures) {
      final n = (item['name'] ?? '').toLowerCase();
      final v = (item['value'] ?? '').toLowerCase();
      if (matcher(n, v)) return true;
    }
    for (final item in variant.missingFeatures) {
      final n = (item['name'] ?? '').toLowerCase();
      if (matcher(n, '')) return false;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Compare Vehicles')),
      body: _loadingInitial
          ? const Center(child: CircularProgressIndicator())
          : _selected.isEmpty
              ? const Center(child: Text('No vehicles available to compare.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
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
                                          onTap: () => _pickVehicle(idx),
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
                                              const SizedBox(height: 2),
                                              Text(
                                                'Change Model',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      theme.colorScheme.primary,
                                                ),
                                              ),
                                            ],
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
                    const SizedBox(height: 14),
                    if (_selected.length >= 2) ...[
                      _CompareRow(
                        label: 'Ex-Showroom Price',
                        left: _selectedVariant1 != null
                            ? 'Rs. ${_selectedVariant1!.exShowroomPriceLakh.toStringAsFixed(2)} Lakh'
                            : _selected[0].formattedPrice,
                        right: _selectedVariant2 != null
                            ? 'Rs. ${_selectedVariant2!.exShowroomPriceLakh.toStringAsFixed(2)} Lakh'
                            : _selected[1].formattedPrice,
                      ),
                      _CompareRow(
                        label: 'Est. On-Road Price',
                        left: _selectedVariant1 != null
                            ? 'Rs. ${_selectedVariant1!.estimatedOnRoadLakh.toStringAsFixed(2)} Lakh'
                            : '-',
                        right: _selectedVariant2 != null
                            ? 'Rs. ${_selectedVariant2!.estimatedOnRoadLakh.toStringAsFixed(2)} Lakh'
                            : '-',
                      ),
                      _CompareRow(
                        label: 'Fuel & Transmission',
                        left: _selectedVariant1 != null
                            ? '${_selectedVariant1!.fuelType} • ${_selectedVariant1!.transmission}'
                            : _selected[0].fuelTypes.join(', '),
                        right: _selectedVariant2 != null
                            ? '${_selectedVariant2!.fuelType} • ${_selectedVariant2!.transmission}'
                            : _selected[1].fuelTypes.join(', '),
                      ),
                      _CompareRow(
                        label: 'Mileage',
                        left: (_selectedVariant1?.mileageDisplay?.isNotEmpty ==
                                true)
                            ? _selectedVariant1!.mileageDisplay!
                            : (_selected[0].bestMileageDisplay ?? '-'),
                        right: (_selectedVariant2?.mileageDisplay?.isNotEmpty ==
                                true)
                            ? _selectedVariant2!.mileageDisplay!
                            : (_selected[1].bestMileageDisplay ?? '-'),
                      ),
                      _CompareRow(
                        label: 'Engine & Power',
                        left: _formatEngineAndPower(
                            _selected[0], _selectedVariant1),
                        right: _formatEngineAndPower(
                            _selected[1], _selectedVariant2),
                      ),
                      _CompareRow(
                        label: 'Seating & Body Type',
                        left:
                            '${_selected[0].seatingCapacity} Seater${_selected[0].bodyType != null && _selected[0].bodyType!.isNotEmpty ? ' • ${_selected[0].bodyType}' : ''}',
                        right:
                            '${_selected[1].seatingCapacity} Seater${_selected[1].bodyType != null && _selected[1].bodyType!.isNotEmpty ? ' • ${_selected[1].bodyType}' : ''}',
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Key Features Comparison',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      ..._buildKeyFeatureRows(),
                    ],
                  ],
                ),
    );
  }

  List<Widget> _buildKeyFeatureRows() {
    final checks =
        <({String label, bool Function(String name, String value) match})>[
      (
        label: 'Sunroof',
        match: (n, _) => n.contains('sunroof'),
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
        label: '360° Camera',
        match: (n, v) =>
            n.contains('360') ||
            (n.contains('parking assist') && v.contains('360')),
      ),
      (
        label: 'Cruise Control',
        match: (n, _) => n.contains('cruise control'),
      ),
      (
        label: 'Alloy Wheels',
        match: (n, v) =>
            n.contains('alloy') || (n.contains('wheel') && v.contains('alloy')),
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
        label: 'Automatic Climate Control',
        match: (n, v) =>
            n.contains('climate control') ||
            (n.contains('air conditioner') && v.contains('automatic')),
      ),
      (
        label: 'Airbags',
        match: (n, _) => n.contains('airbag'),
      ),
    ];

    return checks.map((c) {
      final leftHas = _hasFeature(_selectedVariant1, c.match);
      final rightHas = _hasFeature(_selectedVariant2, c.match);
      return _FeatureCompareRow(
        label: c.label,
        leftStatus: leftHas,
        rightStatus: rightHas,
      );
    }).toList();
  }
}

class _CompareRow extends StatelessWidget {
  final String label;
  final String left;
  final String right;

  const _CompareRow({
    required this.label,
    required this.left,
    required this.right,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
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
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              left,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              right,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureCompareRow extends StatelessWidget {
  final String label;
  final bool? leftStatus;
  final bool? rightStatus;

  const _FeatureCompareRow({
    required this.label,
    required this.leftStatus,
    required this.rightStatus,
  });

  Widget _badge(bool? status) {
    if (status == true) {
      return const Icon(
        Icons.check_circle_rounded,
        color: Color(0xFF16A34A),
        size: 20,
      );
    }
    if (status == false) {
      return Icon(
        Icons.cancel_rounded,
        color: const Color(0xFFE11D48).withValues(alpha: 0.8),
        size: 20,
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
                color: Colors.grey.shade800,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Center(child: _badge(leftStatus)),
          ),
          Expanded(
            flex: 3,
            child: Center(child: _badge(rightStatus)),
          ),
        ],
      ),
    );
  }
}
