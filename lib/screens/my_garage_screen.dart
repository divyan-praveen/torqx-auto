import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/catalog_models.dart';
import '../services/active_visits_service.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/my_garage_service.dart';
import '../widgets/active_service_card.dart';
import 'garage_qr_scanner_screen.dart';

class MyGarageScreen extends StatefulWidget {
  const MyGarageScreen({super.key});

  @override
  State<MyGarageScreen> createState() => _MyGarageScreenState();
}

class _MyGarageScreenState extends State<MyGarageScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabController;
  List<GarageVehicle> _vehicles = const [];
  bool _loading = true;
  List<ActiveVisit> _inServiceVisits = const [];
  final Set<String> _expandedVisitKeys = <String>{};
  bool _loadingInService = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    final memVisits = ActiveVisitsService.instance.getMemoryVisitsForUser(
      AuthService.instance.currentUserNotifier.value?.id,
    );
    if (memVisits != null) {
      _inServiceVisits = memVisits;
      _loadingInService = false;
    }
    _loadVehicles();
    _loadInServiceVisits();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadInServiceVisits();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadInServiceVisits() async {
    final cached = await ActiveVisitsService.instance.getCachedVisits();
    if (cached != null && mounted) {
      setState(() {
        _inServiceVisits = cached;
        _loadingInService = false;
      });
    } else if (_inServiceVisits.isEmpty && mounted) {
      setState(() => _loadingInService = true);
    }

    final visits = await ActiveVisitsService.instance.fetchActiveVisits();
    if (!mounted) return;
    setState(() {
      _inServiceVisits = visits;
      _loadingInService = false;
    });
  }

  Future<void> _loadVehicles() async {
    var list = await MyGarageService.instance.getVehicles();
    if (!mounted) return;
    setState(() {
      _vehicles = list;
      _loading = false;
    });

    final synced = await MyGarageService.instance.syncFromCloud();
    if (mounted && synced.length != list.length ||
        (synced.isNotEmpty &&
            list.isNotEmpty &&
            synced.first.id != list.first.id)) {
      list = synced;
      setState(() => _vehicles = list);
    } else if (mounted && synced.isNotEmpty) {
      list = synced;
      setState(() => _vehicles = list);
    }

    final prefs = await SharedPreferences.getInstance();
    final alreadyRepaired =
        prefs.getBool('my_garage_strict_photo_repaired_v2') == true;

    bool changed = false;
    for (final v in list) {
      final hasInvalidLogo =
          MyGarageService.isInvalidLogoImageUrl(v.cardImageUrl);
      if (!alreadyRepaired ||
          (v.cardImageUrl ?? '').trim().isEmpty ||
          hasInvalidLogo) {
        try {
          final isTwoW = v.vehicleCategory == 'bike';
          final isEv = v.fuelType.toLowerCase() == 'electric';
          final resolved =
              await CatalogDbService.instance.resolveEfficiencyForLookup(
            make: v.brand,
            model: v.modelName,
            fuelType: v.fuelType,
            isTwoWheeler: isTwoW,
          );
          final matched = resolved.matchedModel;
          String? resolvedUrl = resolved.resolvedImageUrl;
          if (MyGarageService.isInvalidLogoImageUrl(resolvedUrl)) {
            resolvedUrl = null;
          }

          // Tier 2: Wikipedia PageImages API fallback if catalog DB has no photo
          if (resolvedUrl == null || resolvedUrl.trim().isEmpty) {
            resolvedUrl =
                await MyGarageService.instance.fetchWikipediaThumbnailUrl(
              make: v.brand,
              model: v.modelName,
              isTwoWheeler: isTwoW,
              isElectric: isEv,
            );
          }

          debugPrint(
            'Resolved cardImageUrl for ${v.displayTitle} (${v.nickname ?? v.id}): $resolvedUrl',
          );

          if (resolvedUrl != null &&
              resolvedUrl.trim().isNotEmpty &&
              !MyGarageService.isInvalidLogoImageUrl(resolvedUrl)) {
            final cleanUrl = resolvedUrl.trim();
            final nextCatalogId = matched?.id ?? v.catalogModelId;
            final nextCategory =
                matched?.vehicleCategory ?? v.vehicleCategory;
            if (v.cardImageUrl != cleanUrl ||
                v.catalogModelId != nextCatalogId ||
                v.vehicleCategory != nextCategory) {
              if ((v.cardImageUrl ?? '').isNotEmpty &&
                  v.cardImageUrl != cleanUrl) {
                await CachedNetworkImage.evictFromCache(v.cardImageUrl!);
              }
              list = await MyGarageService.instance.updateVehicle(
                v.copyWith(
                  catalogModelId: nextCatalogId,
                  cardImageUrl: cleanUrl,
                  vehicleCategory: nextCategory,
                ),
              );
              changed = true;
            }
          } else if (hasInvalidLogo) {
            if ((v.cardImageUrl ?? '').isNotEmpty) {
              await CachedNetworkImage.evictFromCache(v.cardImageUrl!);
            }
            list = await MyGarageService.instance.updateVehicle(
              v.copyWith(clearCardImageUrl: true),
            );
            changed = true;
          }
        } catch (_) {}
      }
    }
    if (!alreadyRepaired) {
      await prefs.setBool('my_garage_strict_photo_repaired_v2', true);
    }
    if (changed && mounted) {
      setState(() => _vehicles = list);
    }
  }

  Future<void> _openChangePhotoSheet(GarageVehicle v) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Photo for ${v.displayTitle}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const Icon(
                    Icons.sync_rounded,
                    color: Color(0xFF0038A8),
                  ),
                  title: const Text(
                    'Re-sync Photo from Catalog',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Match model name strictly against local catalog',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    final resolved = await CatalogDbService.instance
                        .resolveEfficiencyForLookup(
                      make: v.brand,
                      model: v.modelName,
                      fuelType: v.fuelType,
                      isTwoWheeler: v.vehicleCategory == 'bike',
                    );
                    if ((v.cardImageUrl ?? '').isNotEmpty &&
                        v.cardImageUrl != resolved.resolvedImageUrl) {
                      await CachedNetworkImage.evictFromCache(v.cardImageUrl!);
                    }
                    final updated =
                        await MyGarageService.instance.updateVehicle(
                      resolved.resolvedImageUrl != null
                          ? v.copyWith(
                              catalogModelId: resolved.matchedModel?.id,
                              cardImageUrl: resolved.resolvedImageUrl,
                            )
                          : v.copyWith(
                              clearCardImageUrl: true,
                              clearCatalogModelId: true,
                            ),
                    );
                    if (!mounted) return;
                    setState(() => _vehicles = updated);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          resolved.resolvedImageUrl != null
                              ? 'Updated photo for ${v.displayTitle}'
                              : 'No exact catalog photo found for ${v.displayTitle}',
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.search_rounded,
                    color: Color(0xFF059669),
                  ),
                  title: const Text(
                    'Pick Model Manually from Catalog',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Search and select the exact vehicle photo',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await _pickCatalogModelForPhoto(v);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickCatalogModelForPhoto(GarageVehicle v) async {
    String q = v.modelName;
    List<CatalogModel> matches = await CatalogDbService.instance.searchModels(
      query: q,
      category: v.vehicleCategory,
      limit: 20,
      includeZeroPrice: true,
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
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.70,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Pick Exact Model Photo',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    TextFormField(
                      initialValue: q,
                      decoration: InputDecoration(
                        hintText: 'Search model...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (val) async {
                        q = val;
                        final list =
                            await CatalogDbService.instance.searchModels(
                          query: q,
                          category: v.vehicleCategory,
                          limit: 20,
                          includeZeroPrice: true,
                        );
                        if (ctx.mounted) setSheetState(() => matches = list);
                      },
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.separated(
                        itemCount: matches.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final m = matches[idx];
                          final img =
                              CatalogEfficiencyResolver.resolveCardImageUrl(m);
                          return ListTile(
                            leading: Container(
                              width: 56,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: (img ?? '').isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: img!,
                                      width: 56,
                                      height: 42,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) => const Icon(
                                        Icons.directions_car_rounded,
                                      ),
                                    )
                                  : const Icon(Icons.directions_car_rounded),
                            ),
                            title: Text(
                              m.displayTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            subtitle: Text(
                              m.isDiscontinued ? 'Discontinued' : 'Active',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onTap: () async {
                              if ((v.cardImageUrl ?? '').isNotEmpty &&
                                  v.cardImageUrl != img) {
                                await CachedNetworkImage.evictFromCache(
                                  v.cardImageUrl!,
                                );
                              }
                              final updated = await MyGarageService.instance
                                  .updateVehicle(
                                img != null
                                    ? v.copyWith(
                                        catalogModelId: m.id,
                                        cardImageUrl: img,
                                      )
                                    : v.copyWith(
                                        catalogModelId: m.id,
                                        clearCardImageUrl: true,
                                      ),
                              );
                              if (mounted) {
                                setState(() => _vehicles = updated);
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                              }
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

  String _detectFuelCategory(String raw) =>
      CatalogEfficiencyResolver.normalizeFuelCategory(raw);

  double _deriveDefaultEfficiency(
    CatalogModel model,
    CatalogVariant? variant,
    String fuelType,
  ) {
    final extracted = CatalogEfficiencyResolver.extractCatalogEfficiency(
      model,
      variant,
      fuelType,
    );
    if (extracted != null && extracted > 0) return extracted;
    return CatalogEfficiencyResolver.smartBaselineEfficiency(
      vehicleCategory: model.vehicleCategory,
      fuelType: fuelType,
      modelName: '${model.brand} ${model.modelName}',
    );
  }

  Future<void> _openAddVehicleSheet() async {
    final result = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AddVehicleSheet(
        isGarageEmpty: _vehicles.isEmpty,
        detectFuelCategory: _detectFuelCategory,
        deriveDefaultEfficiency: _deriveDefaultEfficiency,
      ),
    );
    if (!mounted) return;
    if (result is GarageVehicle) {
      await _loadVehicles();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text('Saved ${result.displayTitle} to My Garage'),
        ),
      );
    } else if (result is CatalogModel) {
      await _openConfigureAndSaveDialog(result);
    }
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
    final showAddFab =
        _tabController.index == 0 && !_loading && _vehicles.isNotEmpty;
    final showScanFab = _tabController.index == 1;
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        toolbarHeight: 46,
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        title: const Text('My Garage'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(38),
          child: TabBar(
            controller: _tabController,
            indicatorColor: Colors.white,
            indicatorWeight: 2.5,
            labelPadding: EdgeInsets.zero,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            tabs: const [
              Tab(height: 36, text: 'My Vehicles'),
              Tab(height: 36, text: 'In Service'),
            ],
          ),
        ),
      ),
      floatingActionButton: showAddFab
          ? FloatingActionButton.extended(
              backgroundColor: const Color(0xFF0038A8),
              foregroundColor: Colors.white,
              onPressed: _openAddVehicleSheet,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Add Vehicle',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          : (showScanFab
              ? FloatingActionButton.extended(
                  backgroundColor: const Color(0xFF0038A8),
                  foregroundColor: Colors.white,
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const GarageQrScannerScreen(),
                      ),
                    );
                    if (mounted) {
                      _loadInServiceVisits();
                    }
                  },
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text(
                    'Scan Garage QR',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                )
              : null),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildMyVehiclesTab(),
          _buildInServiceTab(),
        ],
      ),
    );
  }

  Widget _buildInServiceTab() {
    if (_loadingInService) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _loadInServiceVisits,
      child: _inServiceVisits.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(28),
              children: const [
                SizedBox(height: 60),
                Icon(
                  Icons.build_circle_outlined,
                  size: 64,
                  color: Color(0xFF94A3B8),
                ),
                SizedBox(height: 12),
                Text(
                  'No Vehicles in Service',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Scan a TorqX Garage QR code at check-in to track live service progress and bill updates here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              itemCount: _inServiceVisits.length + 1,
              itemBuilder: (_, idx) {
                if (idx == _inServiceVisits.length) {
                  return const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Long-press a delivered or cancelled visit to remove it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  );
                }
                final visit = _inServiceVisits[idx];
                final key = visit.visitKey;
                final isExpanded = _expandedVisitKeys.contains(key);
                return ActiveServiceCard(
                  visit: visit,
                  isExpanded: isExpanded,
                  showHeaderBill: false,
                  onTap: () {
                    setState(() {
                      if (isExpanded) {
                        _expandedVisitKeys.remove(key);
                      } else {
                        _expandedVisitKeys.add(key);
                      }
                    });
                  },
                  onLongPress: () => _handleVisitLongPress(visit),
                  expandedContent: _buildVisitBillDropdown(visit),
                );
              },
            ),
    );
  }

  Future<void> _handleVisitLongPress(ActiveVisit visit) async {
    final s = visit.status.trim().toLowerCase();
    final isRemovable =
        s.contains('deliver') || s.contains('complet') || s.contains('cancel') || s.contains('dismiss');
    if (!isRemovable) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Active service visits can be removed once Delivered or Cancelled.',
          ),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Service Record?'),
        content: Text(
          'Remove ${visit.vehicleNumber} (${visit.garageName}) from your In Service list?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ActiveVisitsService.instance.deleteVisit(visit);
    if (!mounted) return;
    setState(() {
      _inServiceVisits =
          _inServiceVisits.where((v) => v.visitKey != visit.visitKey).toList();
      _expandedVisitKeys.remove(visit.visitKey);
    });
  }

  String _formatRupee(double amount) {
    return '₹${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';
  }

  Widget _buildVisitBillDropdown(ActiveVisit visit) {
    final lowerStatus = visit.status.trim().toLowerCase();
    final isCancelled =
        lowerStatus.contains('cancel') || lowerStatus.contains('dismiss');

    Widget content;
    if (isCancelled) {
      content = const Text(
        'Job was cancelled — no charges applicable.',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFFDC2626),
        ),
      );
    } else if (visit.billItems.isNotEmpty) {
      final total = visit.billTotal ??
          visit.billItems.fold<double>(
              0.0, (sum, item) => sum + (item.price * item.quantity));
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < visit.billItems.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    visit.billItems[i].quantity > 1
                        ? '${visit.billItems[i].name} × ${visit.billItems[i].quantity}'
                        : visit.billItems[i].name,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _formatRupee(
                      visit.billItems[i].price * visit.billItems[i].quantity),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Total Bill',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Text(
                _formatRupee(total),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0038A8),
                ),
              ),
            ],
          ),
        ],
      );
    } else if (visit.billTotal != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Total Bill',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Text(
                _formatRupee(visit.billTotal!),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0038A8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Itemized bill available at the garage',
            style: TextStyle(
              fontSize: 11.5,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      );
    } else {
      content = const Text(
        'Bill will appear once work is ready for pickup.',
        style: TextStyle(
          fontSize: 12.5,
          color: Color(0xFF64748B),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: content,
    );
  }

  Widget _buildMyVehiclesTab() {
    return _loading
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
                          GestureDetector(
                            onTap: () => _openChangePhotoSheet(v),
                            child: Container(
                              width: 64,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: (v.cardImageUrl ?? '').isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: v.cardImageUrl!,
                                      width: 64,
                                      height: 48,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) => Icon(
                                        v.vehicleCategory == 'bike'
                                            ? Icons.two_wheeler_rounded
                                            : Icons.directions_car_rounded,
                                        color: const Color(0xFF64748B),
                                      ),
                                    )
                                  : Icon(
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
                              } else if (action == 'photo') {
                                await _openChangePhotoSheet(v);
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
                                value: 'photo',
                                child: Text('Change / Refresh Photo'),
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
                );
  }
}

class _AddVehicleSheet extends StatefulWidget {
  final bool isGarageEmpty;
  final String Function(String raw) detectFuelCategory;
  final double Function(
    CatalogModel model,
    CatalogVariant? variant,
    String fuelType,
  ) deriveDefaultEfficiency;

  const _AddVehicleSheet({
    required this.isGarageEmpty,
    required this.detectFuelCategory,
    required this.deriveDefaultEfficiency,
  });

  @override
  State<_AddVehicleSheet> createState() => _AddVehicleSheetState();
}

class _AddVehicleSheetState extends State<_AddVehicleSheet> {
  final TextEditingController _plateCtrl = TextEditingController();
  final TextEditingController _plateMileageCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  String _category = 'car';
  List<CatalogModel> _results = const [];
  bool _loadingCatalog = true;
  bool _lookingUpPlate = false;
  bool _savingPlate = false;
  String? _plateNotice;
  bool _plateIsError = false;
  Map<String, dynamic>? _plateVehicle;
  CatalogModel? _matchedCatalogModel;
  bool _plateIsTwoWheeler = false;
  String? _resolvedPlateImageUrl;
  bool _mileageFromCatalog = false;
  double _resolvedClaimedMileage = 18.5;

  @override
  void initState() {
    super.initState();
    _reloadCatalog();
  }

  @override
  void dispose() {
    _plateCtrl.dispose();
    _plateMileageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reloadCatalog() async {
    final list = await CatalogDbService.instance.searchModels(
      query: _searchCtrl.text,
      category: _category,
      limit: 30,
    );
    if (!mounted) return;
    setState(() {
      _results = list;
      _loadingCatalog = false;
    });
  }

  Future<void> _lookupPlate() async {
    final cleanPlate = _plateCtrl.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleanPlate.length < 4) {
      setState(() {
        _plateNotice = 'Please enter a valid registration number.';
        _plateIsError = true;
        _plateVehicle = null;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    if (!await AuthService.instance.isSignedIn()) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Please sign in to lookup vehicles by plate number'),
        ),
      );
      final ok = await AuthService.instance.ensureSignedIn(context);
      if (!ok || !mounted) return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _lookingUpPlate = true;
      _plateNotice = null;
      _plateIsError = false;
      _plateVehicle = null;
      _matchedCatalogModel = null;
      _plateIsTwoWheeler = false;
      _resolvedPlateImageUrl = null;
    });

    try {
      final headers = await AuthService.instance.authHeaders();
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/vehicle/$cleanPlate'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final veh = (body['vehicle'] is Map)
            ? Map<String, dynamic>.from(body['vehicle'] as Map)
            : body;

        final make = (veh['make'] ?? '').toString().trim();
        final model = (veh['model'] ?? '').toString().trim();
        final rawFuel = (veh['fuel_type'] ?? 'Petrol').toString();
        final detectedFuel = widget.detectFuelCategory(rawFuel);
        final rawType = (veh['vehicle_type'] ?? '').toString().toLowerCase();
        final isTwoW = rawType.contains('2') ||
            rawType.contains('bike') ||
            rawType.contains('scooter') ||
            rawType.contains('motorcycle');

        final resolved =
            await CatalogDbService.instance.resolveEfficiencyForLookup(
          make: make,
          model: model,
          fuelType: detectedFuel,
          isTwoWheeler: isTwoW,
        );

        final resolvedTwoW = resolved.matchedModel != null
            ? resolved.matchedModel!.vehicleCategory == 'bike'
            : isTwoW;
        String? resolvedImageUrl = resolved.resolvedImageUrl;
        if (MyGarageService.isInvalidLogoImageUrl(resolvedImageUrl)) {
          resolvedImageUrl = null;
        }
        if (resolvedImageUrl == null || resolvedImageUrl.trim().isEmpty) {
          resolvedImageUrl =
              await MyGarageService.instance.fetchWikipediaThumbnailUrl(
            make: make,
            model: model,
            isTwoWheeler: resolvedTwoW,
            isElectric: detectedFuel == 'Electric',
          );
        }

        if (!mounted) return;
        _plateMileageCtrl.text = resolved.efficiency.toStringAsFixed(1);
        setState(() {
          _lookingUpPlate = false;
          _plateVehicle = veh;
          _matchedCatalogModel = resolved.matchedModel;
          _plateIsTwoWheeler = resolvedTwoW;
          _resolvedPlateImageUrl = resolvedImageUrl;
          _mileageFromCatalog = resolved.fromCatalog;
          _resolvedClaimedMileage = resolved.efficiency;
        });
      } else if (res.statusCode == 404) {
        setState(() {
          _lookingUpPlate = false;
          _plateVehicle = null;
          _plateIsError = false;
          _plateNotice =
              "Plate not found — we've sent it to our team to verify. Pick your vehicle below to add it now.";
        });
      } else {
        setState(() {
          _lookingUpPlate = false;
          _plateIsError = true;
          _plateNotice =
              'Lookup failed (HTTP ${res.statusCode}). Please retry or pick below.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _lookingUpPlate = false;
        _plateIsError = true;
        _plateNotice =
            'Network timeout while looking up plate. Tap Search to retry.';
      });
    }
  }

  Future<void> _savePlateVehicle() async {
    final veh = _plateVehicle;
    if (veh == null || _savingPlate) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _savingPlate = true);

    final make = (veh['make'] ?? '').toString().trim();
    final model = (veh['model'] ?? '').toString().trim();
    final fuel =
        widget.detectFuelCategory((veh['fuel_type'] ?? 'Petrol').toString());
    final rawType = (veh['vehicle_type'] ?? '').toString().toLowerCase();
    final isTwoW = _matchedCatalogModel != null
        ? _matchedCatalogModel!.vehicleCategory == 'bike'
        : (_plateIsTwoWheeler ||
            rawType.contains('2') ||
            rawType.contains('bike') ||
            rawType.contains('scooter') ||
            rawType.contains('motorcycle'));
    final parsed = double.tryParse(_plateMileageCtrl.text.trim());
    final reg = (veh['registration_number'] ?? _plateCtrl.text)
        .toString()
        .toUpperCase();

    final resolvedBrand = make.isNotEmpty
        ? make
        : (_matchedCatalogModel?.brand ?? 'Vehicle');
    final resolvedModel = model.isNotEmpty
        ? model
        : (_matchedCatalogModel?.modelName ?? reg);
    String? resolvedPhotoUrl = _resolvedPlateImageUrl ??
        CatalogEfficiencyResolver.resolveCardImageUrl(_matchedCatalogModel);
    if (resolvedPhotoUrl == null ||
        resolvedPhotoUrl.trim().isEmpty ||
        MyGarageService.isInvalidLogoImageUrl(resolvedPhotoUrl)) {
      resolvedPhotoUrl =
          await MyGarageService.instance.fetchWikipediaThumbnailUrl(
        make: resolvedBrand,
        model: resolvedModel,
        isTwoWheeler: isTwoW,
        isElectric: fuel.toLowerCase() == 'electric',
      );
    }

    final newVeh = GarageVehicle(
      id: '${reg}_${DateTime.now().millisecondsSinceEpoch}',
      catalogModelId: _matchedCatalogModel?.id,
      brand: resolvedBrand,
      modelName: resolvedModel,
      vehicleCategory: isTwoW ? 'bike' : 'car',
      fuelType: fuel,
      customMileage: parsed,
      cardImageUrl: resolvedPhotoUrl,
      nickname: reg,
      isDefault: widget.isGarageEmpty,
    );

    await MyGarageService.instance.addVehicle(newVeh);
    if (!mounted) return;
    Navigator.of(context).pop(newVeh);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.90,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const Text(
              'Lookup by Plate Number',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                    ],
                    decoration: InputDecoration(
                      hintText: 'e.g. KA03AH3572',
                      prefixIcon: const Icon(
                        Icons.confirmation_number_outlined,
                        size: 18,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    onSubmitted: (_) => _lookupPlate(),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    onPressed: _lookingUpPlate ? null : _lookupPlate,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0038A8),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _lookingUpPlate
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          )
                        : const Text(
                            'Search',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                ),
              ],
            ),
            if (_plateNotice != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _plateIsError
                      ? const Color(0xFFFEF2F2)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _plateIsError
                        ? const Color(0xFFFECACA)
                        : const Color(0xFFFDE68A),
                  ),
                ),
                child: Text(
                  _plateNotice!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _plateIsError
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
            if (_plateVehicle != null) ...[
              const SizedBox(height: 8),
              Builder(
                builder: (_) {
                  final veh = _plateVehicle!;
                  final make = (veh['make'] ?? '').toString().trim();
                  final model = (veh['model'] ?? '').toString().trim();
                  final fuel = widget.detectFuelCategory(
                    (veh['fuel_type'] ?? 'Petrol').toString(),
                  );
                  final year = veh['year']?.toString() ?? '';
                  final color = veh['color']?.toString() ?? '';
                  final unit = fuel == 'Electric'
                      ? 'km/kWh'
                      : (fuel == 'CNG' ? 'km/kg' : 'km/L');

                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 64,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ((_resolvedPlateImageUrl ??
                                              CatalogEfficiencyResolver
                                                  .resolveCardImageUrl(
                                                      _matchedCatalogModel)) ??
                                          '')
                                      .isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: (_resolvedPlateImageUrl ??
                                          CatalogEfficiencyResolver
                                              .resolveCardImageUrl(
                                                  _matchedCatalogModel))!,
                                      width: 64,
                                      height: 48,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) => Icon(
                                        _plateIsTwoWheeler
                                            ? Icons.two_wheeler_rounded
                                            : Icons.directions_car_rounded,
                                        color: const Color(0xFF64748B),
                                      ),
                                    )
                                  : Icon(
                                      _plateIsTwoWheeler
                                          ? Icons.two_wheeler_rounded
                                          : Icons.directions_car_rounded,
                                      color: const Color(0xFF64748B),
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$make $model'.trim(),
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0038A8),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      fuel,
                                      if (year.isNotEmpty) year,
                                      if (color.isNotEmpty) color,
                                    ].join(' • '),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF334155),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _plateMileageCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  labelText: 'Mileage ($unit)',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              onPressed:
                                  _savingPlate ? null : _savePlateVehicle,
                              child: const Text(
                                'Save to My Garage',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _mileageFromCatalog
                              ? 'Catalog claimed: ${_resolvedClaimedMileage.toStringAsFixed(1)} $unit (editable)'
                              : 'Estimated baseline — enter your real mileage',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1),
            ),
            const Text(
              'Or Search Catalog',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Cars'),
                  selected: _category == 'car',
                  onSelected: (_) {
                    setState(() => _category = 'car');
                    _reloadCatalog();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Bikes'),
                  selected: _category == 'bike',
                  onSelected: (_) {
                    setState(() => _category = 'bike');
                    _reloadCatalog();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchCtrl,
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
              onChanged: (_) => _reloadCatalog(),
            ),
            const SizedBox(height: 8),
            _loadingCatalog
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : _results.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text('No matching vehicles found.'),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _results.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final m = _results[idx];
                          return ListTile(
                            leading: Container(
                              width: 56,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: m.cardImageUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: m.cardImageUrl,
                                      width: 56,
                                      height: 42,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) => const Icon(
                                        Icons.directions_car_rounded,
                                      ),
                                    )
                                  : const Icon(Icons.directions_car_rounded),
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
                            onTap: () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              Navigator.of(context).pop(m);
                            },
                          );
                        },
                      ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}
