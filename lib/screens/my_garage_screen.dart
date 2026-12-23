import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../services/my_garage_service.dart';
import '../widgets/torqx_brand_header.dart';

class MyGarageScreen extends StatefulWidget {
  const MyGarageScreen({super.key});

  @override
  State<MyGarageScreen> createState() => _MyGarageScreenState();
}

class _MyGarageScreenState extends State<MyGarageScreen> {
  List<GarageVehicle> _vehicles = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadVehicles();
  }

  Future<void> _loadVehicles() async {
    final list = await MyGarageService.instance.getVehicles();
    if (!mounted) return;
    setState(() {
      _vehicles = list;
      _loading = false;
    });
  }

  String _detectFuelCategory(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('electric') || lower.contains('kwh') || lower == 'ev') {
      return 'Electric';
    }
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('diesel')) return 'Diesel';
    return 'Petrol';
  }

  double _deriveDefaultEfficiency(
    CatalogModel model,
    CatalogVariant? variant,
    String fuelType,
  ) {
    final isTwoW = model.vehicleCategory == 'bike';
    if (fuelType == 'Electric') {
      if (variant != null) {
        final allSpecs = {
          ...variant.specifications,
          ...variant.fullSpecifications,
        };
        double? rangeKm;
        double? batteryKwh;
        for (final entry in allSpecs.entries) {
          final k = entry.key.toLowerCase();
          final numMatch =
              RegExp(r'(\d+(?:\.\d+)?)').firstMatch(entry.value.toString());
          final numVal =
              numMatch != null ? double.tryParse(numMatch.group(1)!) : null;
          if (numVal == null || numVal <= 0) continue;
          if (k.contains('range') && rangeKm == null) {
            rangeKm = numVal;
          } else if (k.contains('battery') && batteryKwh == null) {
            batteryKwh = numVal;
          }
        }
        if (rangeKm != null && batteryKwh != null && batteryKwh > 0) {
          return double.parse(
            (rangeKm / batteryKwh).clamp(3.0, 60.0).toStringAsFixed(1),
          );
        }
      }
      return isTwoW ? 30.0 : 6.5;
    }

    double mileage = model.numericMileage;
    if (variant?.mileageDisplay != null) {
      final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(variant!.mileageDisplay!);
      if (m != null) {
        mileage = double.tryParse(m.group(1)!) ?? mileage;
      }
    }
    if (mileage <= 0) {
      return isTwoW ? 45.0 : (fuelType == 'CNG' ? 24.0 : 18.0);
    }
    return mileage;
  }

  Future<void> _openAddVehicleSheet() async {
    String category = 'car';
    String query = '';
    List<CatalogModel> results = await CatalogDbService.instance.searchModels(
      query: '',
      category: category,
      limit: 30,
    );
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> reload() async {
              final list = await CatalogDbService.instance.searchModels(
                query: query,
                category: category,
                limit: 30,
              );
              if (ctx.mounted) {
                setSheetState(() => results = list);
              }
            }

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Add Vehicle to My Garage',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Cars'),
                          selected: category == 'car',
                          onSelected: (_) {
                            category = 'car';
                            reload();
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Bikes'),
                          selected: category == 'bike',
                          onSelected: (_) {
                            category = 'bike';
                            reload();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'Search brand or model (active & discontinued)',
                        prefixIcon: const Icon(Icons.search_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (val) {
                        query = val;
                        reload();
                      },
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: results.isEmpty
                          ? const Center(
                              child: Text('No matching vehicles found.'),
                            )
                          : ListView.separated(
                              itemCount: results.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final m = results[idx];
                                return ListTile(
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: m.cardImageUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: m.cardImageUrl,
                                            width: 52,
                                            height: 38,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, _, _) =>
                                                const Icon(
                                              Icons.directions_car_rounded,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.directions_car_rounded,
                                          ),
                                  ),
                                  title: Text(
                                    m.displayTitle,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${m.fuelTypes.join(', ')}${m.isDiscontinued ? ' • Discontinued' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: const Icon(
                                    Icons.add_circle_outline_rounded,
                                    color: Color(0xFF0038A8),
                                  ),
                                  onTap: () async {
                                    Navigator.of(sheetCtx).pop();
                                    await _openConfigureAndSaveDialog(m);
                                  },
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
      },
    );
  }

  Future<void> _openConfigureAndSaveDialog(CatalogModel model) async {
    final detail = await CatalogDbService.instance.getModelDetail(model.slug);
    final variants = detail?.variants ?? const <CatalogVariant>[];
    CatalogVariant? selectedVariant =
        variants.isNotEmpty ? variants.first : null;
    String fuelType = _detectFuelCategory(
      selectedVariant?.fuelType ??
          (model.fuelTypes.isNotEmpty ? model.fuelTypes.first : 'Petrol'),
    );
    final mileageCtrl = TextEditingController(
      text: _deriveDefaultEfficiency(model, selectedVariant, fuelType)
          .toStringAsFixed(1),
    );
    final nicknameCtrl = TextEditingController();

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDialogState) {
            final unit = fuelType == 'Electric'
                ? 'km/kWh'
                : (fuelType == 'CNG' ? 'km/kg' : 'km/L');
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: Text(
                'Save ${model.displayTitle}',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (variants.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        initialValue: selectedVariant?.id,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Variant (Optional)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        items: variants
                            .map(
                              (v) => DropdownMenuItem<int>(
                                value: v.id,
                                child: Text(
                                  v.variantName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (id) {
                          final v = variants.firstWhere(
                            (e) => e.id == id,
                            orElse: () => variants.first,
                          );
                          final f = _detectFuelCategory(v.fuelType);
                          setDialogState(() {
                            selectedVariant = v;
                            fuelType = f;
                            mileageCtrl.text =
                                _deriveDefaultEfficiency(model, v, f)
                                    .toStringAsFixed(1);
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: mileageCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Real-World Efficiency ($unit)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nicknameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Nickname (Optional, e.g. Daily Drive)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0038A8),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final parsedMileage =
                        double.tryParse(mileageCtrl.text.trim());
                    final nick = nicknameCtrl.text.trim();
                    final newVehicle = GarageVehicle(
                      id: '${model.id}_${DateTime.now().millisecondsSinceEpoch}',
                      catalogModelId: model.id,
                      brand: model.brand,
                      modelName: model.modelName,
                      variantName: selectedVariant?.variantName,
                      vehicleCategory: model.vehicleCategory,
                      fuelType: fuelType,
                      customMileage: parsedMileage,
                      cardImageUrl: model.cardImageUrl,
                      nickname: nick.isNotEmpty ? nick : null,
                      isDefault: _vehicles.isEmpty,
                    );
                    final updated =
                        await MyGarageService.instance.addVehicle(newVehicle);
                    if (mounted) {
                      setState(() => _vehicles = updated);
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Save Vehicle'),
                ),
              ],
            );
          },
        );
      },
    );
    mileageCtrl.dispose();
    nicknameCtrl.dispose();
  }

  Future<void> _openEditVehicleDialog(GarageVehicle v) async {
    final mileageCtrl = TextEditingController(
      text: v.customMileage?.toStringAsFixed(1) ?? '',
    );
    final nickCtrl = TextEditingController(text: v.nickname ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Edit ${v.displayTitle}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: mileageCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Custom Efficiency (${v.efficiencyUnit})',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nickCtrl,
              decoration: InputDecoration(
                labelText: 'Nickname (Optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0038A8),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final parsed = double.tryParse(mileageCtrl.text.trim());
              final nick = nickCtrl.text.trim();
              final updated = await MyGarageService.instance.updateVehicle(
                v.copyWith(
                  customMileage: parsed ?? v.customMileage,
                  nickname: nick.isNotEmpty ? nick : null,
                ),
              );
              if (mounted) setState(() => _vehicles = updated);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    mileageCtrl.dispose();
    nickCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: const TorqXBrandHeader(
        title: 'My Garage',
        showBackButton: true,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        onPressed: _openAddVehicleSheet,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add Vehicle',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _vehicles.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.garage_outlined,
                          size: 64,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Your Garage is Empty',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Save your cars or bikes with your real-world mileage for instant 1-tap Trip Planner calculations.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 18),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0038A8),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                          ),
                          onPressed: _openAddVehicleSheet,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add Vehicle'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
                  itemCount: _vehicles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final v = _vehicles[idx];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: v.isDefault
                              ? const Color(0xFF0038A8)
                              : const Color(0xFFE2E8F0),
                          width: v.isDefault ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: (v.cardImageUrl ?? '').isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: v.cardImageUrl!,
                                    width: 72,
                                    height: 54,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) => Container(
                                      width: 72,
                                      height: 54,
                                      color: const Color(0xFFF1F5F9),
                                      child: const Icon(
                                        Icons.directions_car_rounded,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  )
                                : Container(
                                    width: 72,
                                    height: 54,
                                    color: const Color(0xFFF1F5F9),
                                    child: Icon(
                                      v.vehicleCategory == 'bike'
                                          ? Icons.two_wheeler_rounded
                                          : Icons.directions_car_rounded,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        v.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                    ),
                                    if (v.isDefault)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEFF6FF),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Default',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0038A8),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if ((v.variantName ?? '').isNotEmpty ||
                                    (v.nickname ?? '').isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      if ((v.nickname ?? '').isNotEmpty)
                                        v.nickname!,
                                      if ((v.variantName ?? '').isNotEmpty)
                                        v.variantName!,
                                    ].join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFECFDF5),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        v.fuelType,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (v.customMileage != null)
                                      Text(
                                        '${v.customMileage!.toStringAsFixed(1)} ${v.efficiencyUnit}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF334155),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (action) async {
                              if (action == 'default') {
                                final updated = await MyGarageService.instance
                                    .setDefaultVehicle(v.id);
                                if (mounted) {
                                  setState(() => _vehicles = updated);
                                }
                              } else if (action == 'edit') {
                                await _openEditVehicleDialog(v);
                              } else if (action == 'delete') {
                                final updated = await MyGarageService.instance
                                    .removeVehicle(v.id);
                                if (mounted) {
                                  setState(() => _vehicles = updated);
                                }
                              }
                            },
                            itemBuilder: (_) => [
                              if (!v.isDefault)
                                const PopupMenuItem(
                                  value: 'default',
                                  child: Text('Set as Default'),
                                ),
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit Mileage / Nickname'),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  'Delete',
                                  style: TextStyle(color: Color(0xFFDC2626)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
