import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../models/catalog_models.dart';
import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/used_marketplace_service.dart';
import '../services/used_valuation_service.dart';
import '../widgets/location_picker_map_sheet.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import '../widgets/used_valuation_card.dart';
import 'dealer_portal_screen.dart';
import 'my_used_listings_screen.dart';

class SellUsedVehicleScreen extends StatefulWidget {
  final String initialCategory;
  final UsedVehicleListing? existingListing;
  final int? initialDealerId;
  final int? initialBranchId;

  const SellUsedVehicleScreen({
    super.key,
    this.initialCategory = 'car',
    this.existingListing,
    this.initialDealerId,
    this.initialBranchId,
  });

  @override
  State<SellUsedVehicleScreen> createState() => _SellUsedVehicleScreenState();
}

class _SellUsedVehicleScreenState extends State<SellUsedVehicleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  static const List<int> _mfgYears = [
    2026, 2025, 2024, 2023, 2022, 2021, 2020, 2019, 2018, 2017, 2016,
    2015, 2014, 2013, 2012, 2011, 2010, 2009, 2008, 2007, 2006, 2005,
    2004, 2003, 2002, 2001, 2000, 1999, 1998, 1997, 1996, 1995,
  ];

  static const List<String> _carFeatures = [
    'Alloy / Mag Wheels',
    'Touchscreen',
    'Apple CarPlay / Android Auto',
    'Sunroof',
    'ADAS',
    'Leather Seats',
    '360° Camera',
    'Reverse Camera',
    '6 Airbags',
    'Ventilated Seats',
    'Auto Climate Control',
    'Cruise Control',
    'Push Button Start',
    'LED Headlamps',
    'Rear AC Vents',
    'Full Service History',
  ];

  static const List<String> _bikeFeatures = [
    'Dual-Channel ABS',
    'Single-Channel ABS',
    'Disc Brakes',
    'Digital / TFT Cluster',
    'Bluetooth & Navigation',
    'LED Headlamp',
    'Alloy Wheels',
    'Tubeless Tyres',
    'USB Charging',
    'Traction Control',
    'Quickshifter',
    'Keyless Ignition',
    'Full Service History',
  ];

  // Dealership state
  DealerProfile? _dealer;
  List<DealerBranch> _allBranches = [];
  bool _postAsDealer = false;
  bool _userToggledPostingAs = false;
  int? _selectedBranchId;

  // Vehicle fields
  late String _category;
  final _plateCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _variantCtrl = TextEditingController();
  CatalogModel? _selectedModel;
  CatalogVariant? _selectedVariant;
  int _selectedYear = 2021;
  String _fuelType = 'Petrol';
  String _transmission = 'Manual';
  final _kmCtrl = TextEditingController();
  int _ownerNumber = 1;
  final _colorCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _cityCtrl = TextEditingController(text: 'Bengaluru');
  final _localityCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _allowPhoneView = false;

  // Geolocation state
  double? _latitude;
  double? _longitude;
  bool _capturingLocation = false;
  bool _locationError = false;

  final List<String> _existingPhotoUrls = [];
  final List<File> _pickedPhotos = [];
  final Set<String> _selectedFeatures = {};
  bool _lookingUpPlate = false;
  bool _submitting = false;
  String? _submitStatus;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingListing;
    if (existing != null) {
      _category = existing.vehicleCategory == 'bike' ? 'bike' : 'car';
      _plateCtrl.text = existing.registrationNumber ?? '';
      _brandCtrl.text = existing.brand;
      _modelCtrl.text = existing.modelName;
      _variantCtrl.text = existing.variantName ?? '';
      _selectedYear = _mfgYears.contains(existing.mfgYear) ? existing.mfgYear : 2021;
      _fuelType = _normalizeFuel(existing.fuelType);
      _transmission = _normalizeTransmission(existing.transmission);
      _kmCtrl.text = '${existing.kmDriven}';
      _ownerNumber = existing.ownerNumber.clamp(1, 4);
      _colorCtrl.text = existing.color ?? '';
      _priceCtrl.text = '${existing.askingPrice}';
      _cityCtrl.text = existing.city;
      _localityCtrl.text = existing.locality ?? '';
      _latitude = existing.latitude;
      _longitude = existing.longitude;
      _descCtrl.text = existing.description ?? '';
      _allowPhoneView = existing.showPhoneToLoggedIn;
      _phoneCtrl.text = existing.contactPhone ?? '';
      _existingPhotoUrls.addAll(existing.photoUrls);
      _selectedFeatures.addAll(existing.features);
      _postAsDealer = existing.isDealer;
      _selectedBranchId = existing.branchId;
      _resolveCatalogForExisting(existing);
    } else {
      _category = widget.initialCategory == 'bike' ? 'bike' : 'car';
      final instant = UsedMarketplaceService.instantMyDealership;
      if (instant != null) {
        _applyDealershipBundle(instant, fromBackgroundRefresh: false);
      } else if (widget.initialDealerId != null) {
        _postAsDealer = true;
        _selectedBranchId = widget.initialBranchId;
      }
      if (!_postAsDealer || _latitude == null || _longitude == null) {
        _captureCurrentGps(silent: true);
      }
    }
    _loadDealershipAndUser();
  }

  Future<void> _resolveCatalogForExisting(UsedVehicleListing existing) async {
    try {
      final models = await CatalogDbService.instance.getModelsByBrand(
        existing.brand,
        category: _category,
      );
      if (!mounted) return;
      CatalogModel? matchedModel;
      final targetModel = existing.modelName.trim().toLowerCase();
      for (final m in models) {
        if (m.modelName.trim().toLowerCase() == targetModel) {
          matchedModel = m;
          break;
        }
      }
      if (matchedModel == null) return;
      CatalogVariant? matchedVariant;
      final targetVar = (existing.variantName ?? '').trim().toLowerCase();
      if (targetVar.isNotEmpty) {
        final variants = await CatalogDbService.instance.getVariantsForModel(matchedModel.id);
        for (final v in variants) {
          if (v.variantName.trim().toLowerCase() == targetVar) {
            matchedVariant = v;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _selectedModel = matchedModel;
        _selectedVariant = matchedVariant;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _plateCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _variantCtrl.dispose();
    _kmCtrl.dispose();
    _colorCtrl.dispose();
    _priceCtrl.dispose();
    _cityCtrl.dispose();
    _localityCtrl.dispose();
    _descCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _applyBranchLocation(DealerBranch branch) {
    if (branch.city.trim().isNotEmpty) {
      _cityCtrl.text = branch.city.trim();
    }
    if ((branch.address ?? '').trim().isNotEmpty) {
      _localityCtrl.text = branch.address!.trim();
    }
    if (branch.latitude != null && branch.longitude != null) {
      _latitude = branch.latitude;
      _longitude = branch.longitude;
      _locationError = false;
    }
  }

  void _applyDealershipBundle(
    MyDealershipBundle bundle, {
    required bool fromBackgroundRefresh,
  }) {
    final combined = [...bundle.branches, ...bundle.managedBranches];
    _dealer = bundle.dealer;
    _allBranches = combined;

    final hasDealerAccess = _dealer != null || combined.isNotEmpty;
    if (widget.existingListing == null && hasDealerAccess && !_userToggledPostingAs) {
      _postAsDealer = true;
    }

    if (combined.isNotEmpty) {
      final requestedBranchId = _selectedBranchId ?? widget.initialBranchId;
      final matched = requestedBranchId != null
          ? combined.where((b) => b.id == requestedBranchId).toList()
          : <DealerBranch>[];
      final chosen = matched.isNotEmpty ? matched.first : combined.first;
      _selectedBranchId = chosen.id;
      if (widget.existingListing == null && _postAsDealer && (!fromBackgroundRefresh || _latitude == null)) {
        _applyBranchLocation(chosen);
      }
    }
  }

  Future<void> _loadDealershipAndUser() async {
    try {
      final user = await AuthService.instance.getUser();
      if (user?.phone != null && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = user!.phone!;
      }
      if (_dealer == null && _allBranches.isEmpty) {
        final diskBundle = await UsedMarketplaceService.instance.getCachedMyDealershipFromDisk();
        if (diskBundle != null && mounted) {
          setState(() => _applyDealershipBundle(diskBundle, fromBackgroundRefresh: false));
        }
      }
      final res = await UsedMarketplaceService.instance.fetchMyDealership();
      if (mounted) {
        setState(() => _applyDealershipBundle(res, fromBackgroundRefresh: true));
      }
    } catch (_) {}
  }

  Future<void> _captureCurrentGps({bool silent = false}) async {
    if (_capturingLocation) return;
    setState(() => _capturingLocation = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enable device GPS or use Pick on Map.')),
          );
        }
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location permission denied. Use Pick on Map instead.')),
          );
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      final geo = await LocationPickerMapSheet.reverseGeocode(
        pos.latitude,
        pos.longitude,
      );

      if (!mounted) return;
      setState(() {
        _latitude = pos.latitude;
        _longitude = pos.longitude;
        _locationError = false;
        if (geo.city.isNotEmpty) _cityCtrl.text = geo.city;
        if (geo.locality.isNotEmpty) _localityCtrl.text = geo.locality;
      });
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not fetch GPS. Try Pick on Map.')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturingLocation = false);
    }
  }

  Future<void> _openMapPicker() async {
    final picked = await LocationPickerMapSheet.show(
      context,
      initialLat: _latitude,
      initialLng: _longitude,
      initialCity: _cityCtrl.text,
      initialLocality: _localityCtrl.text,
    );
    if (picked != null && mounted) {
      setState(() {
        _latitude = picked.latitude;
        _longitude = picked.longitude;
        _locationError = false;
        if (picked.city.isNotEmpty) _cityCtrl.text = picked.city;
        _localityCtrl.text = picked.locality;
      });
    }
  }

  String _normalizeFuel(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('diesel')) return 'Diesel';
    if (lower.contains('cng')) return 'CNG';
    if (lower.contains('electric') || lower.contains('ev')) return 'Electric';
    if (lower.contains('hybrid')) return 'Hybrid';
    return 'Petrol';
  }

  String _normalizeTransmission(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('auto') ||
        lower.contains('amt') ||
        lower.contains('cvt') ||
        lower.contains('dct') ||
        lower.contains('dsg') ||
        lower.contains('ivt') ||
        lower.contains('at')) {
      return 'Automatic';
    }
    return 'Manual';
  }

  Future<void> _autoFillFromPlate() async {
    final plate = _plateCtrl.text.trim();
    if (plate.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid registration number (e.g. KA04MN1254)')),
      );
      return;
    }
    setState(() => _lookingUpPlate = true);
    try {
      final v = await UsedMarketplaceService.instance.lookupVehiclePlate(plate);
      if (!mounted) return;
      if (v == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plate details not found — please fill manually.')),
        );
      } else {
        final vType = (v['vehicle_type'] ?? '').toString().toLowerCase();
        var nextCategory = _category;
        if (vType.contains('2') || vType.contains('bike') || vType.contains('scooter')) {
          nextCategory = 'bike';
        }

        final rawMake = (v['make'] ?? '').toString().trim();
        final rawModel = (v['model'] ?? '').toString().trim();

        String matchedBrand = rawMake;
        CatalogModel? matchedModel;

        if (rawMake.isNotEmpty) {
          final brands = await CatalogDbService.instance.getBrands(category: nextCategory);
          final makeLower = rawMake.toLowerCase();
          for (final b in brands) {
            final bLower = b.brand.toLowerCase();
            if (bLower == makeLower || bLower.contains(makeLower) || makeLower.contains(bLower)) {
              matchedBrand = b.brand;
              break;
            }
          }
          if (rawModel.isNotEmpty) {
            final models = await CatalogDbService.instance.getModelsByBrand(
              matchedBrand,
              category: nextCategory,
            );
            final modelLower = rawModel.toLowerCase();
            for (final m in models) {
              final mLower = m.modelName.toLowerCase();
              if (mLower == modelLower || mLower.contains(modelLower) || modelLower.contains(mLower)) {
                matchedModel = m;
                break;
              }
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _category = nextCategory;
          if (matchedBrand.isNotEmpty) _brandCtrl.text = matchedBrand;
          if (matchedModel != null) {
            _selectedModel = matchedModel;
            _modelCtrl.text = matchedModel.modelName;
          } else if (rawModel.isNotEmpty) {
            _selectedModel = null;
            _modelCtrl.text = rawModel;
          }
          _variantCtrl.clear();
          _selectedVariant = null;

          final parsedYear = int.tryParse((v['year'] ?? '').toString());
          if (parsedYear != null && _mfgYears.contains(parsedYear)) {
            _selectedYear = parsedYear;
          }
          if ((v['color'] ?? '').toString().isNotEmpty) {
            _colorCtrl.text = v['color'].toString();
          }
          final fuel = (v['fuel_type'] ?? '').toString();
          if (fuel.isNotEmpty) {
            _fuelType = _normalizeFuel(fuel);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vehicle details auto-filled!')),
        );
      }
    } finally {
      if (mounted) setState(() => _lookingUpPlate = false);
    }
  }

  Future<String?> _promptManualEntry(String title, String hint, String initial) async {
    final ctrl = TextEditingController(text: initial);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: hint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0038A8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    return (res != null && res.isNotEmpty) ? res : null;
  }

  Future<void> _pickBrand(FormFieldState<String> fieldState) async {
    final brands = await CatalogDbService.instance.getBrands(category: _category);
    if (!mounted) return;

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = query.isEmpty
                ? brands
                : brands
                    .where((b) => b.brand.toLowerCase().contains(query.toLowerCase()))
                    .toList();
            return FractionallySizedBox(
              heightFactor: 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _category == 'bike' ? 'Select Bike Brand' : 'Select Car Brand',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      onChanged: (v) => setModalState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Search brand...',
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
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: filtered.length + 1,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        if (i == filtered.length) {
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFEFF6FF),
                              child: Icon(Icons.edit_outlined, color: Color(0xFF0038A8), size: 18),
                            ),
                            title: const Text(
                              'Other (Enter manually)',
                              style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0038A8)),
                            ),
                            onTap: () => Navigator.of(ctx).pop('__OTHER__'),
                          );
                        }
                        final b = filtered[i];
                        return ListTile(
                          leading: b.logoUrl.isNotEmpty
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CachedNetworkImage(
                                    imageUrl: b.logoUrl,
                                    width: 34,
                                    height: 34,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, _, _) =>
                                        const Icon(Icons.directions_car_outlined, size: 22),
                                  ),
                                )
                              : const Icon(Icons.directions_car_outlined, size: 22),
                          title: Text(b.brand, style: const TextStyle(fontWeight: FontWeight.w600)),
                          onTap: () => Navigator.of(ctx).pop(b.brand),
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

    if (result == null || !mounted) return;
    String chosen = result;
    if (result == '__OTHER__') {
      final manual = await _promptManualEntry('Enter Brand Name', 'e.g. Maruti Suzuki', _brandCtrl.text);
      if (manual == null || !mounted) return;
      chosen = manual;
    }

    setState(() {
      if (_brandCtrl.text.trim() != chosen) {
        _brandCtrl.text = chosen;
        _modelCtrl.clear();
        _variantCtrl.clear();
        _selectedModel = null;
        _selectedVariant = null;
      }
    });
    fieldState.didChange(chosen);
  }

  Future<void> _pickModel(FormFieldState<String> fieldState) async {
    final brand = _brandCtrl.text.trim();
    if (brand.isEmpty) return;

    final models = await CatalogDbService.instance.getModelsByBrand(
      brand,
      category: _category,
    );
    if (!mounted) return;

    final result = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = query.isEmpty
                ? models
                : models
                    .where((m) => m.modelName.toLowerCase().contains(query.toLowerCase()))
                    .toList();
            return FractionallySizedBox(
              heightFactor: 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Select $brand Model',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      onChanged: (v) => setModalState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Search model...',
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
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: filtered.length + 1,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        if (i == filtered.length) {
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFEFF6FF),
                              child: Icon(Icons.edit_outlined, color: Color(0xFF0038A8), size: 18),
                            ),
                            title: const Text(
                              'Other (Enter manually)',
                              style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0038A8)),
                            ),
                            onTap: () => Navigator.of(ctx).pop('__OTHER__'),
                          );
                        }
                        final m = filtered[i];
                        return ListTile(
                          title: Text(m.modelName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: m.isDiscontinued
                              ? Text(
                                  m.discontinuedLabel,
                                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                                )
                              : null,
                          trailing: m.fuelTypes.isNotEmpty
                              ? Text(
                                  m.fuelTypes.first,
                                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                                )
                              : null,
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

    if (result == null || !mounted) return;
    if (result == '__OTHER__') {
      final manual = await _promptManualEntry('Enter Model Name', 'e.g. Swift', _modelCtrl.text);
      if (manual == null || !mounted) return;
      setState(() {
        _selectedModel = null;
        _selectedVariant = null;
        _modelCtrl.text = manual;
        _variantCtrl.clear();
      });
      fieldState.didChange(manual);
      return;
    }

    final model = result as CatalogModel;
    setState(() {
      _selectedModel = model;
      _selectedVariant = null;
      _modelCtrl.text = model.modelName;
      _variantCtrl.clear();
      if (model.fuelTypes.isNotEmpty) {
        _fuelType = _normalizeFuel(model.fuelTypes.first);
      }
    });
    fieldState.didChange(model.modelName);
  }

  Future<void> _pickVariant() async {
    if (_selectedModel == null) {
      if (_modelCtrl.text.trim().isEmpty) return;
      final manual = await _promptManualEntry(
        'Enter Variant (Optional)',
        'e.g. VXi / ZXi+',
        _variantCtrl.text,
      );
      if (manual != null && mounted) {
        setState(() => _variantCtrl.text = manual);
      }
      return;
    }

    final variants = await CatalogDbService.instance.getVariantsForModel(_selectedModel!.id);
    if (!mounted) return;

    final result = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = query.isEmpty
                ? variants
                : variants
                    .where((v) => v.variantName.toLowerCase().contains(query.toLowerCase()))
                    .toList();
            return FractionallySizedBox(
              heightFactor: 0.72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Select ${_selectedModel!.modelName} Variant',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      onChanged: (v) => setModalState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Search variant...',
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
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: filtered.length + 1,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        if (i == filtered.length) {
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFEFF6FF),
                              child: Icon(Icons.edit_outlined, color: Color(0xFF0038A8), size: 18),
                            ),
                            title: const Text(
                              'Other (Enter manually)',
                              style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0038A8)),
                            ),
                            onTap: () => Navigator.of(ctx).pop('__OTHER__'),
                          );
                        }
                        final v = filtered[i];
                        return ListTile(
                          title: Text(v.variantName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '${v.fuelType} • ${v.transmission}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                          onTap: () => Navigator.of(ctx).pop(v),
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

    if (result == null || !mounted) return;
    if (result == '__OTHER__') {
      final manual = await _promptManualEntry(
        'Enter Variant (Optional)',
        'e.g. VXi / ZXi+',
        _variantCtrl.text,
      );
      if (manual != null && mounted) {
        setState(() => _variantCtrl.text = manual);
      }
      return;
    }

    final variant = result as CatalogVariant;
    setState(() {
      _selectedVariant = variant;
      _variantCtrl.text = variant.variantName;
      _fuelType = _normalizeFuel(variant.fuelType);
      _transmission = _normalizeTransmission(variant.transmission);
    });
  }

  Widget _buildSelectorTile({
    required String label,
    required String value,
    required String placeholder,
    required bool enabled,
    required VoidCallback onTap,
    String? errorText,
  }) {
    final hasValue = value.trim().isNotEmpty;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: _softInputDecoration(
          label: label,
          enabled: enabled,
          errorText: errorText,
          suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
        child: Text(
          hasValue ? value : placeholder,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            color: !enabled
                ? const Color(0xFF9CA3AF)
                : (hasValue ? const Color(0xFF111827) : const Color(0xFF6B7280)),
          ),
        ),
      ),
    );
  }

  InputDecoration _softInputDecoration({
    required String label,
    String? hint,
    bool enabled = true,
    String? errorText,
    Widget? suffixIcon,
  }) {
    final radius = BorderRadius.circular(14);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      enabled: enabled,
      errorText: errorText,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFF1F5F9)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.4),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required Widget child,
  }) {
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

  Future<void> _pickImages() async {
    final remaining = 8 - (_existingPhotoUrls.length + _pickedPhotos.length);
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: const Text('Maximum 8 photos allowed. Remove a photo to add another.'),
        ),
      );
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Add Vehicle Photos',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Capture live photos or choose up to $remaining from your gallery',
                style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
              ),
              const SizedBox(height: 16),
              Material(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(ctx).pop('camera'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0E7FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.camera_alt_outlined,
                            color: Color(0xFF0038A8),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Take Photo (Camera)',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: Color(0xFF6B7280)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(ctx).pop('gallery'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0E7FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.photo_library_outlined,
                            color: Color(0xFF0038A8),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Choose from Gallery',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: Color(0xFF6B7280)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    color: Color(0xFF6B7280),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || choice == null) return;
    if (choice == 'camera') {
      await _pickFromCamera();
    } else if (choice == 'gallery') {
      await _pickFromGallery(remaining);
    }
  }

  Future<void> _pickFromCamera() async {
    final photo = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 78,
      maxWidth: 1280,
    );
    if (photo != null && mounted) {
      setState(() {
        _pickedPhotos.add(File(photo.path));
      });
    }
  }

  Future<void> _pickFromGallery(int remaining) async {
    if (remaining <= 0) return;
    if (remaining == 1) {
      final single = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1280,
      );
      if (single != null && mounted) {
        setState(() {
          _pickedPhotos.add(File(single.path));
        });
      }
      return;
    }
    final picked = await _picker.pickMultiImage(
      imageQuality: 78,
      maxWidth: 1280,
      limit: remaining,
    );
    if (picked.isNotEmpty && mounted) {
      final capped = picked.take(remaining).map((x) => File(x.path));
      setState(() {
        _pickedPhotos.addAll(capped);
      });
      if (picked.length > remaining) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: const Text(
              'Maximum 8 photos allowed. Only the first 8 selected photos were added.',
            ),
          ),
        );
      }
    }
  }

  int? _parseDigitsInt(String raw) {
    final digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return null;
    return int.tryParse(digitsOnly);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final kmDriven = _parseDigitsInt(_kmCtrl.text);
    if (kmDriven == null || kmDriven < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter valid KM driven')),
      );
      return;
    }
    final askingPrice = _parseDigitsInt(_priceCtrl.text);
    if (askingPrice == null || askingPrice <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid asking price')),
      );
      return;
    }
    final mfgYear = int.tryParse(
          _selectedYear.toString().replaceAll(RegExp(r'[^0-9]'), ''),
        ) ??
        DateTime.now().year;
    if (_latitude == null || _longitude == null) {
      setState(() => _locationError = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please capture vehicle location using Use Current GPS or Pick on Map.'),
        ),
      );
      return;
    }
    if (_existingPhotoUrls.isEmpty && _pickedPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least 1 photo of your vehicle.')),
      );
      return;
    }
    if (widget.existingListing == null && _postAsDealer && _selectedBranchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a showroom branch.')),
      );
      return;
    }

    setState(() {
      _submitting = true;
      _submitStatus = _pickedPhotos.isNotEmpty
          ? 'Uploading photo 1 of ${_pickedPhotos.length}...'
          : (widget.existingListing != null ? 'Saving changes...' : 'Publishing listing...');
    });
    TorqxMuscleCarLoader.showModal(
      context,
      title: widget.existingListing != null
          ? 'Updating your listing...'
          : 'Publishing your vehicle...',
      subtitle: _submitStatus,
    );
    try {
      final uploadedUrls = _pickedPhotos.isNotEmpty
          ? await UsedMarketplaceService.instance.uploadPhotos(
              _pickedPhotos,
              onProgress: (current, total) {
                if (mounted) {
                  setState(() => _submitStatus = 'Uploading photo $current of $total...');
                }
              },
            )
          : <String>[];
      if (mounted) {
        setState(() {
          _submitStatus = widget.existingListing != null
              ? 'Saving changes...'
              : 'Publishing listing...';
        });
      }
      final allPhotoUrls = [..._existingPhotoUrls, ...uploadedUrls];

      final payload = <String, dynamic>{
        'seller_type': _postAsDealer ? 'dealer' : 'individual',
        'dealer_id': _postAsDealer ? _dealer?.id : null,
        'branch_id': _postAsDealer ? _selectedBranchId : null,
        'vehicle_category': _category,
        if (_selectedModel != null) 'catalog_model_id': _selectedModel!.id,
        'brand': _brandCtrl.text.trim(),
        'model_name': _modelCtrl.text.trim(),
        'variant_name': _variantCtrl.text.trim().isNotEmpty ? _variantCtrl.text.trim() : null,
        'mfg_year': mfgYear,
        'fuel_type': _fuelType,
        'transmission': _transmission,
        'km_driven': kmDriven,
        'owner_number': _ownerNumber,
        'color': _colorCtrl.text.trim().isNotEmpty ? _colorCtrl.text.trim() : null,
        'asking_price': askingPrice,
        'registration_number': _plateCtrl.text.trim().isNotEmpty ? _plateCtrl.text.trim() : null,
        'city': _cityCtrl.text.trim(),
        'locality': _localityCtrl.text.trim().isNotEmpty ? _localityCtrl.text.trim() : null,
        'latitude': _latitude,
        'longitude': _longitude,
        'description': _descCtrl.text.trim().isNotEmpty ? _descCtrl.text.trim() : null,
        'features': _selectedFeatures.toList(),
        'photo_urls': allPhotoUrls,
        'show_phone_to_logged_in': _allowPhoneView,
        'contact_phone': _phoneCtrl.text.trim().isNotEmpty ? _phoneCtrl.text.trim() : null,
      };

      if (widget.existingListing != null) {
        await UsedMarketplaceService.instance.updateListing(
          widget.existingListing!.id,
          payload,
        );
        if (!mounted) return;
        TorqxMuscleCarLoader.hideModal(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Listing updated!')),
        );
        Navigator.of(context).pop(true);
      } else {
        await UsedMarketplaceService.instance.createListing(payload);
        if (!mounted) return;
        TorqxMuscleCarLoader.hideModal(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vehicle published for 30 days!')),
        );
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const MyUsedListingsScreen()),
        );
      }
    } catch (e) {
      if (mounted) {
        TorqxMuscleCarLoader.hideModal(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) {
        TorqxMuscleCarLoader.hideModal(context);
        setState(() {
          _submitting = false;
          _submitStatus = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDealerAccess = _dealer != null || _allBranches.isNotEmpty;
    final hasGps = _latitude != null && _longitude != null;
    final locationLabel = [
      if (_localityCtrl.text.trim().isNotEmpty) _localityCtrl.text.trim(),
      if (_cityCtrl.text.trim().isNotEmpty) _cityCtrl.text.trim(),
    ].join(', ');

    final totalPhotos = _existingPhotoUrls.length + _pickedPhotos.length;
    final hasModelPreview =
        _brandCtrl.text.trim().isNotEmpty && _modelCtrl.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        title: Text(
          widget.existingListing != null
              ? (_category == 'bike' ? 'Edit Bike' : 'Edit Car')
              : (_category == 'bike' ? 'Sell Bike' : 'Sell Car'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _submitting ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0038A8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _submitting
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const TorqxMuscleCarLoader(
                            compact: true,
                            height: 24,
                          ),
                          if (_submitStatus != null) ...[
                            const SizedBox(width: 10),
                            Text(
                              _submitStatus!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      )
                    : Text(
                        widget.existingListing != null ? 'Save Changes' : 'Publish Listing',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
              ),
            ),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            // Top Pills Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _category == 'bike'
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_filled_rounded,
                        size: 16,
                        color: const Color(0xFF0038A8),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _category == 'bike' ? 'Bike' : 'Car',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const DealerPortalScreen()),
                      );
                      _loadDealershipAndUser();
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.storefront_outlined, size: 15, color: Color(0xFF0038A8)),
                          SizedBox(width: 6),
                          Text(
                            'Dealer Portal ›',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0038A8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (hasDealerAccess) ...[
              _buildSectionCard(
                title: 'POSTING AS',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _PostingAsTile(
                            selected: !_postAsDealer,
                            icon: Icons.person_outline_rounded,
                            label: 'Personal Owner',
                            onTap: () => setState(() {
                              _userToggledPostingAs = true;
                              _postAsDealer = false;
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _PostingAsTile(
                            selected: _postAsDealer,
                            icon: Icons.storefront_rounded,
                            label: _dealer?.dealershipName ?? 'Dealership',
                            showVerified: _dealer?.isGstVerified == true,
                            onTap: () {
                              setState(() {
                                _userToggledPostingAs = true;
                                _postAsDealer = true;
                                if (_allBranches.isNotEmpty) {
                                  final current = _allBranches
                                      .where((b) => b.id == _selectedBranchId)
                                      .toList();
                                  final branch =
                                      current.isNotEmpty ? current.first : _allBranches.first;
                                  _selectedBranchId = branch.id;
                                  if (widget.existingListing == null) {
                                    _applyBranchLocation(branch);
                                  }
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    if (_postAsDealer && _allBranches.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: _selectedBranchId,
                        decoration: _softInputDecoration(label: 'Showroom Branch *'),
                        items: _allBranches
                            .map(
                              (b) => DropdownMenuItem(
                                value: b.id,
                                child: Text('${b.branchName} (${b.city})'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          setState(() {
                            _selectedBranchId = v;
                            if (v != null) {
                              final matched = _allBranches.where((b) => b.id == v).toList();
                              if (matched.isNotEmpty) {
                                _applyBranchLocation(matched.first);
                              }
                            }
                          });
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Card 1: Registration Plate
            _buildSectionCard(
              title: 'REGISTRATION PLATE (OPTIONAL)',
              child: Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _plateCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: _softInputDecoration(
                        label: 'Registration Number',
                        hint: 'e.g. KA04MN1254',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      onPressed: _lookingUpPlate ? null : _autoFillFromPlate,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0038A8),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _lookingUpPlate
                          ? const TorqxMuscleCarLoader(
                              compact: true,
                              height: 24,
                            )
                          : const Text(
                              'Auto-Fill',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Card 2: Vehicle Specifications
            _buildSectionCard(
              title: 'VEHICLE SPECIFICATIONS',
              child: Column(
                children: [
                  if (hasModelPreview) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF4F4F6),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: (_selectedModel?.cardImageUrl.isNotEmpty ?? false)
                                ? CachedNetworkImage(
                                    imageUrl: _selectedModel!.cardImageUrl,
                                    width: 64,
                                    height: 44,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) => Container(
                                      width: 64,
                                      height: 44,
                                      color: const Color(0xFFE0E7FF),
                                      child: const Icon(Icons.directions_car_filled_rounded, color: Color(0xFF0038A8)),
                                    ),
                                  )
                                : Container(
                                    width: 64,
                                    height: 44,
                                    color: const Color(0xFFE0E7FF),
                                    child: Icon(
                                      _category == 'bike'
                                          ? Icons.two_wheeler_rounded
                                          : Icons.directions_car_filled_rounded,
                                      color: const Color(0xFF0038A8),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$_selectedYear ${_brandCtrl.text.trim()} ${_modelCtrl.text.trim()}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: Color(0xFF111827),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$_fuelType • $_transmission',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF6B7280),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: FormField<String>(
                          initialValue: _brandCtrl.text,
                          validator: (_) => _brandCtrl.text.trim().isEmpty ? 'Required' : null,
                          builder: (fieldState) => _buildSelectorTile(
                            label: 'Brand *',
                            value: _brandCtrl.text,
                            placeholder: 'Select Brand',
                            enabled: true,
                            errorText: fieldState.errorText,
                            onTap: () => _pickBrand(fieldState),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FormField<String>(
                          initialValue: _modelCtrl.text,
                          validator: (_) => _modelCtrl.text.trim().isEmpty ? 'Required' : null,
                          builder: (fieldState) => _buildSelectorTile(
                            label: 'Model *',
                            value: _modelCtrl.text,
                            placeholder: _brandCtrl.text.trim().isEmpty ? 'Pick Brand first' : 'Select Model',
                            enabled: _brandCtrl.text.trim().isNotEmpty,
                            errorText: fieldState.errorText,
                            onTap: () => _pickModel(fieldState),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildSelectorTile(
                          label: 'Variant (Optional)',
                          value: _variantCtrl.text,
                          placeholder: _modelCtrl.text.trim().isEmpty ? 'Pick Model first' : 'Select Variant',
                          enabled: _modelCtrl.text.trim().isNotEmpty,
                          onTap: _pickVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _selectedYear,
                          decoration: _softInputDecoration(label: 'Mfg Year *'),
                          items: _mfgYears
                              .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                              .toList(),
                          onChanged: (v) => setState(() => _selectedYear = v ?? 2021),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _fuelType,
                          decoration: _softInputDecoration(label: 'Fuel'),
                          items: const ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid']
                              .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                              .toList(),
                          onChanged: (v) => setState(() => _fuelType = v ?? 'Petrol'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _transmission,
                          decoration: _softInputDecoration(label: 'Transmission'),
                          items: const ['Manual', 'Automatic']
                              .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                              .toList(),
                          onChanged: (v) => setState(() => _transmission = v ?? 'Manual'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _kmCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _softInputDecoration(label: 'KM Driven *'),
                          validator: (v) => (_parseDigitsInt(v ?? '') == null) ? 'Valid KM' : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _ownerNumber,
                          decoration: _softInputDecoration(label: 'Owner'),
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('1st Owner')),
                            DropdownMenuItem(value: 2, child: Text('2nd Owner')),
                            DropdownMenuItem(value: 3, child: Text('3rd Owner')),
                            DropdownMenuItem(value: 4, child: Text('4th+ Owner')),
                          ],
                          onChanged: (v) => setState(() => _ownerNumber = v ?? 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _colorCtrl,
                    decoration: _softInputDecoration(label: 'Color (Optional)'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Card 3: Photos
            _buildSectionCard(
              title: 'PHOTOS ($totalPhotos OF 8)',
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (int i = 0; i < _existingPhotoUrls.length; i++)
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: CachedNetworkImage(
                              imageUrl: _existingPhotoUrls[i],
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                            ),
                          ),
                          if (i == 0)
                            Positioned(
                              bottom: 4,
                              left: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0038A8).withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Cover',
                                  style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: GestureDetector(
                              onTap: () => setState(() => _existingPhotoUrls.removeAt(i)),
                              child: const CircleAvatar(
                                radius: 11,
                                backgroundColor: Colors.black87,
                                child: Icon(Icons.close, size: 13, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    for (int i = 0; i < _pickedPhotos.length; i++)
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.file(_pickedPhotos[i], width: 76, height: 76, fit: BoxFit.cover),
                          ),
                          if (_existingPhotoUrls.isEmpty && i == 0)
                            Positioned(
                              bottom: 4,
                              left: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0038A8).withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Cover',
                                  style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: GestureDetector(
                              onTap: () => setState(() => _pickedPhotos.removeAt(i)),
                              child: const CircleAvatar(
                                radius: 11,
                                backgroundColor: Colors.black87,
                                child: Icon(Icons.close, size: 13, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (totalPhotos < 8)
                      InkWell(
                        onTap: _pickImages,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_outlined, color: Color(0xFF0038A8), size: 22),
                              SizedBox(height: 4),
                              Text('Add', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0038A8))),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Card 4: Top Features
            _buildSectionCard(
              title: 'TOP FEATURES (OPTIONAL)',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: (_category == 'bike' ? _bikeFeatures : _carFeatures).map((feat) {
                  final selected = _selectedFeatures.contains(feat);
                  return FilterChip(
                    label: Text(
                      feat,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? const Color(0xFF0038A8) : const Color(0xFF374151),
                      ),
                    ),
                    selected: selected,
                    showCheckmark: true,
                    checkmarkColor: const Color(0xFF0038A8),
                    selectedColor: const Color(0xFFEEF2FF),
                    backgroundColor: const Color(0xFFF8FAFC),
                    side: BorderSide(
                      color: selected ? const Color(0xFF0038A8) : const Color(0xFFE2E8F0),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedFeatures.add(feat);
                        } else {
                          _selectedFeatures.remove(feat);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            // Card 5: Price, Location & Privacy
            _buildSectionCard(
              title: 'PRICE, LOCATION & PRIVACY',
              child: Column(
                children: [
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _kmCtrl,
                    builder: (_, kmVal, _) {
                      final exShowroomLakh = (_selectedVariant != null &&
                              _selectedVariant!.exShowroomPriceLakh > 0)
                          ? _selectedVariant!.exShowroomPriceLakh
                          : (_selectedModel?.startingPriceLakh ?? 0.0);
                      final kmDriven = _parseDigitsInt(kmVal.text) ?? 0;
                      if (exShowroomLakh <= 0 || kmDriven <= 0) {
                        return const SizedBox.shrink();
                      }
                      final valuation = UsedValuationService.calculate(
                        category: _category,
                        exShowroomLakh: exShowroomLakh,
                        mfgYear: _selectedYear,
                        kmDriven: kmDriven,
                        ownerNumber: _ownerNumber,
                        fuelType: _fuelType,
                        selectedFeatures: _selectedFeatures.toList(),
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: UsedValuationCard(
                          result: valuation,
                          onUseRecommendedPrice: () {
                            setState(() {
                              _priceCtrl.text =
                                  (valuation.fairPriceLakh * 100000)
                                      .round()
                                      .toString();
                            });
                          },
                        ),
                      );
                    },
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _priceCtrl,
                    builder: (_, val, _) {
                      final parsed = _parseDigitsInt(val.text);
                      return TextFormField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: _softInputDecoration(
                          label: 'Asking Price (₹) *',
                          suffixIcon: parsed != null && parsed > 0
                              ? Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        formatUsedRupees(parsed),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0038A8),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : null,
                        ),
                        validator: (v) {
                          final p = _parseDigitsInt(v ?? '');
                          return (p == null || p <= 0) ? 'Valid price required' : null;
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: hasGps
                          ? const Color(0xFFECFDF5)
                          : (_locationError ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: hasGps
                            ? const Color(0xFF6EE7B7)
                            : (_locationError ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0)),
                        width: _locationError && !hasGps ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              hasGps ? Icons.location_on_rounded : Icons.location_off_outlined,
                              size: 18,
                              color: hasGps
                                  ? const Color(0xFF059669)
                                  : (_locationError ? const Color(0xFFDC2626) : const Color(0xFF6B7280)),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _capturingLocation
                                    ? 'Capturing current GPS location...'
                                    : (hasGps
                                        ? 'Location Captured: ${locationLabel.isNotEmpty ? locationLabel : '${_latitude!.toStringAsFixed(4)}, ${_longitude!.toStringAsFixed(4)}'}'
                                        : 'Vehicle GPS location is required — tap Use Current GPS or Pick on Map'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: hasGps
                                      ? const Color(0xFF065F46)
                                      : (_locationError ? const Color(0xFFB91C1C) : const Color(0xFF374151)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _capturingLocation ? null : () => _captureCurrentGps(),
                                icon: _capturingLocation
                                    ? const TorqxMuscleCarLoader(
                                        compact: true,
                                        height: 20,
                                      )
                                    : const Icon(Icons.my_location_rounded, size: 16),
                                label: const Text('Use Current GPS', style: TextStyle(fontSize: 12)),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: _openMapPicker,
                                icon: const Icon(Icons.map_outlined, size: 16),
                                label: const Text('Pick on Map', style: TextStyle(fontSize: 12)),
                                style: FilledButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _cityCtrl,
                          decoration: _softInputDecoration(label: 'City *'),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _localityCtrl,
                          decoration: _softInputDecoration(label: 'Locality (Optional)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _descCtrl,
                    maxLines: 3,
                    decoration: _softInputDecoration(
                      label: 'Description (Service history, accessories, condition)',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Show phone number to logged-in buyers',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Off by default: Chat Only until you share it in chat',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _allowPhoneView,
                    onChanged: (v) => setState(() => _allowPhoneView = v),
                  ),
                  if (_allowPhoneView) ...[
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: _softInputDecoration(label: 'Contact Phone Number'),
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

class _PostingAsTile extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final bool showVerified;
  final VoidCallback onTap;

  const _PostingAsTile({
    required this.selected,
    required this.icon,
    required this.label,
    this.showVerified = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEFF6FF) : const Color(0xFFF9FAFB),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? const Color(0xFF0038A8) : const Color(0xFFE5E7EB),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? const Color(0xFF0038A8) : const Color(0xFF4B5563),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? const Color(0xFF0038A8) : const Color(0xFF1F2937),
                  ),
                ),
              ),
              if (showVerified) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.verified_rounded,
                  size: 16,
                  color: Color(0xFF16A34A),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
