import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/sell_vehicle_type_dialog.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'my_used_listings_screen.dart';
import 'used_chats_inbox_screen.dart';
import 'used_vehicle_detail_screen.dart';

class UsedMarketplaceScreen extends StatefulWidget {
  final String category; // 'car' | 'bike'

  const UsedMarketplaceScreen({super.key, this.category = 'car'});

  @override
  State<UsedMarketplaceScreen> createState() => UsedMarketplaceScreenState();
}

class UsedMarketplaceScreenState extends State<UsedMarketplaceScreen> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _debounce;

  bool _loading = true;
  bool _showSearchBar = true;
  String? _error;
  List<UsedVehicleListing> _listings = [];
  int _unreadCount = 0;
  double? _buyerLat;
  double? _buyerLng;
  String _sortBy = 'newest';
  bool _userChangedSort = false;
  String? _selectedBrand;
  int? _minPrice;
  int? _maxPrice;
  String? _budgetLabel;
  List<({String brand, int count})> _availableBrands = const [];
  Map<String, String> _brandLogoMap = const {};

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load();
    _loadAvailableBrands();
    _initBuyerLocation();
  }

  Future<void> _initBuyerLocation({bool requestIfDenied = false}) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && requestIfDenied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm != LocationPermission.whileInUse &&
          perm != LocationPermission.always) {
        return;
      }

      Position? pos;
      if (!kIsWeb) {
        try {
          pos = await Geolocator.getLastKnownPosition();
        } catch (_) {}
      }
      pos ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );
      if (!mounted) return;
      final hadCoords = _buyerLat != null && _buyerLng != null;
      setState(() {
        _buyerLat = pos!.latitude;
        _buyerLng = pos.longitude;
        if (!_userChangedSort) {
          _sortBy = 'nearest';
        }
      });
      if (!hadCoords || _sortBy == 'nearest') {
        _load(forceRefresh: true);
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant UsedMarketplaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      _showSearchBar = true;
      _selectedBrand = null;
      _minPrice = null;
      _maxPrice = null;
      _budgetLabel = null;
      _availableBrands = const [];
      _load();
      _loadAvailableBrands();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (_searchCtrl.text.isNotEmpty || pos.pixels <= 12) {
      if (!_showSearchBar) {
        setState(() => _showSearchBar = true);
      }
      return;
    }
    final dir = pos.userScrollDirection;
    if (dir == ScrollDirection.reverse && _showSearchBar) {
      setState(() => _showSearchBar = false);
    } else if (dir == ScrollDirection.forward && !_showSearchBar) {
      setState(() => _showSearchBar = true);
    }
  }

  Future<void> refresh() => _load(forceRefresh: true);

  Future<void> _loadUnreadCount() async {
    if (!await AuthService.instance.isSignedIn()) {
      if (mounted) setState(() => _unreadCount = 0);
      return;
    }
    try {
      final res = await UsedMarketplaceService.instance.fetchChats();
      final total = res.buying.fold<int>(0, (s, c) => s + c.buyerUnreadCount) +
          res.selling.fold<int>(0, (s, c) => s + c.sellerUnreadCount);
      if (mounted) setState(() => _unreadCount = total);
    } catch (_) {}
  }

  Future<void> _loadAvailableBrands() async {
    try {
      final catalogBrands = await CatalogDbService.instance.getBrands(
        category: widget.category,
      );
      if (mounted) {
        final logoMap = <String, String>{};
        for (final cb in catalogBrands) {
          final key = cb.brand.trim().toLowerCase();
          if (key.isNotEmpty && cb.logoUrl.trim().isNotEmpty) {
            logoMap[key] = cb.logoUrl.trim();
          }
        }
        setState(() => _brandLogoMap = logoMap);
      }
    } catch (_) {}

    try {
      final brands = await UsedMarketplaceService.instance.fetchAvailableUsedBrands(
        category: widget.category,
      );
      if (mounted) {
        setState(() => _availableBrands = brands);
      }
    } catch (_) {}
  }

  List<({String brand, int count})> _effectiveAvailableBrands() {
    if (_availableBrands.isNotEmpty) return _availableBrands;
    final counts = <String, int>{};
    for (final l in _listings) {
      final b = l.brand.trim();
      if (b.isNotEmpty) {
        counts[b] = (counts[b] ?? 0) + 1;
      }
    }
    final list = counts.entries
        .map((e) => (brand: e.key, count: e.value))
        .toList()
      ..sort((a, b) {
        final cmp = b.count.compareTo(a.count);
        return cmp != 0 ? cmp : a.brand.compareTo(b.brand);
      });
    return list;
  }

  String? _logoUrlForBrand(String brand) {
    return _brandLogoMap[brand.trim().toLowerCase()];
  }

  Widget _buildBrandLogoWidget(String brand, {double size = 36}) {
    final url = _logoUrlForBrand(brand);
    final parts = brand.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final monogram = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : (brand.trim().length >= 2
            ? brand.trim().substring(0, 2).toUpperCase()
            : brand.trim().toUpperCase());

    Widget fallback() => Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            color: Color(0xFFF3F4F6),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            monogram,
            style: TextStyle(
              fontSize: size * 0.34,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF111827),
            ),
          ),
        );

    if (url == null || url.isEmpty) return fallback();

    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        memCacheWidth: 96,
        memCacheHeight: 96,
        fit: BoxFit.contain,
        errorWidget: (_, _, _) => fallback(),
      ),
    );
  }

  Future<void> _showBrandSheet() async {
    final brands = _effectiveAvailableBrands();
    final isBike = widget.category == 'bike';

    Widget buildBrandRow({
      required bool isSelected,
      required Widget logo,
      required String title,
      String? countLabel,
      required VoidCallback onTap,
    }) {
      return Material(
        color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? const Color(0xFF0038A8) : const Color(0xFFE5E7EB),
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  alignment: Alignment.center,
                  child: logo,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                if (countLabel != null) ...[
                  Text(
                    countLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Icon(
                  isSelected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: isSelected ? const Color(0xFF0038A8) : const Color(0xFFD1D5DB),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final picked = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          20 + MediaQuery.of(ctx).viewPadding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Filter by Brand',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                ),
                Material(
                  color: const Color(0xFFF3F4F6),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.pop(ctx),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: Color(0xFF4B5563),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.6,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  buildBrandRow(
                    isSelected: _selectedBrand == null,
                    logo: const Icon(
                      Icons.apps_rounded,
                      size: 20,
                      color: Color(0xFF111827),
                    ),
                    title: 'All Brands',
                    onTap: () => Navigator.pop(ctx, ''),
                  ),
                  for (final b in brands) ...[
                    const SizedBox(height: 8),
                    buildBrandRow(
                      isSelected: _selectedBrand?.toLowerCase() == b.brand.toLowerCase(),
                      logo: _buildBrandLogoWidget(b.brand, size: 28),
                      title: b.brand,
                      countLabel:
                          '${b.count} ${isBike ? (b.count == 1 ? 'bike' : 'bikes') : (b.count == 1 ? 'car' : 'cars')}',
                      onTap: () => Navigator.pop(ctx, b.brand),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedBrand = picked.isEmpty ? null : picked;
    });
    _load(forceRefresh: true);
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final isDefaultUnfiltered = _searchCtrl.text.trim().isEmpty &&
        _selectedBrand == null &&
        _minPrice == null &&
        _maxPrice == null;

    if (!forceRefresh && isDefaultUnfiltered) {
      final memCached = UsedMarketplaceService.instance.getCachedListingsInMemory(
        category: widget.category,
      );
      if (memCached != null && memCached.isNotEmpty) {
        if (mounted) {
          setState(() {
            _listings = memCached;
            _loading = false;
            _error = null;
          });
        }
      } else {
        final diskCached = await UsedMarketplaceService.instance.getCachedFeedFromDisk(
          widget.category,
        );
        if (mounted && diskCached.isNotEmpty && _listings.isEmpty) {
          setState(() {
            _listings = diskCached;
            _loading = false;
            _error = null;
          });
        }
      }
    }

    if (mounted && _listings.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final items = await UsedMarketplaceService.instance.fetchListings(
        category: widget.category,
        brand: _selectedBrand,
        minPrice: _minPrice,
        maxPrice: _maxPrice,
        search: _searchCtrl.text,
        lat: _buyerLat,
        lng: _buyerLng,
        sort: _sortBy,
        forceRefresh: forceRefresh || isDefaultUnfiltered,
      );
      if (mounted) {
        setState(() {
          _listings = items;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        final raw = e.toString().replaceFirst('Exception: ', '');
        final lower = raw.toLowerCase();
        final isNetworkError = lower.contains('clientexception') ||
            lower.contains('socketexception') ||
            lower.contains('failed host lookup');
        setState(() {
          if (_listings.isEmpty) {
            _error = isNetworkError
                ? 'No internet connection. Please check your network and tap Retry.'
                : raw;
          }
          _loading = false;
        });
      }
    } finally {
      if (mounted) {
        _loadUnreadCount();
      }
    }
  }

  Future<void> _openInbox() async {
    if (!await AuthService.instance.ensureSignedIn(context)) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const UsedChatsInboxScreen()),
    );
    _loadUnreadCount();
  }

  Future<void> _openMyListings() async {
    if (!await AuthService.instance.ensureSignedIn(context)) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MyUsedListingsScreen()),
    );
    _load();
  }

  Future<void> _openSellVehicle() async {
    if (!await AuthService.instance.ensureSignedIn(context)) return;
    if (!mounted) return;
    final posted = await showSellVehicleTypeDialog(context);
    if (posted == true) {
      _load();
    }
  }

  String _sortLabel(String sort) {
    switch (sort) {
      case 'nearest':
        return 'Nearest First';
      case 'km_asc':
        return 'Lowest KM';
      case 'price_asc':
      case 'price_desc':
        return (_buyerLat != null && _buyerLng != null)
            ? 'Nearest First'
            : 'Newest';
      case 'newest':
      default:
        return 'Newest';
    }
  }

  Future<void> _showSortSheet() async {
    const options = [
      (key: 'nearest', label: 'Nearest First', icon: Icons.location_on_outlined),
      (key: 'newest', label: 'Newest', icon: Icons.schedule_rounded),
      (key: 'km_asc', label: 'Lowest KM', icon: Icons.speed_rounded),
    ];
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Sort Vehicles',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              for (final opt in options)
                ListTile(
                  leading: Icon(
                    opt.icon,
                    color: _sortBy == opt.key ? const Color(0xFF111827) : const Color(0xFF4B5563),
                  ),
                  title: Text(
                    opt.label,
                    style: TextStyle(
                      fontWeight: _sortBy == opt.key ? FontWeight.w800 : FontWeight.w500,
                      color: _sortBy == opt.key ? const Color(0xFF111827) : const Color(0xFF111827),
                    ),
                  ),
                  trailing: _sortBy == opt.key
                      ? const Icon(Icons.check_rounded, color: Color(0xFF111827))
                      : null,
                  onTap: () => Navigator.pop(ctx, opt.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _userChangedSort = true;
      _sortBy = picked;
    });
    if (picked == 'nearest' && (_buyerLat == null || _buyerLng == null)) {
      await _initBuyerLocation(requestIfDenied: true);
    }
    _load(forceRefresh: true);
  }

  Future<void> _showBudgetSheet() async {
    final defaultResetSort =
        (_buyerLat != null && _buyerLng != null) ? 'nearest' : 'newest';
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BudgetFilterSheet(
        category: widget.category,
        initialMinPrice: _minPrice,
        initialMaxPrice: _maxPrice,
        initialSortBy: _sortBy,
        defaultResetSort: defaultResetSort,
      ),
    );
    if (result != null && result['applied'] == true && mounted) {
      final nextSort = (result['sortBy'] as String?) ?? _sortBy;
      setState(() {
        _minPrice = result['minPrice'] as int?;
        _maxPrice = result['maxPrice'] as int?;
        _budgetLabel = result['label'] as String?;
        _sortBy = nextSort;
        _userChangedSort = true;
      });
      _load(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBike = widget.category == 'bike';
    final headerTitle = isBike ? 'Used Bikes' : 'Used Cars';
    final fabLabel = isBike ? 'Sell Bike' : 'Sell Car';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openSellVehicle,
          backgroundColor: const Color(0xFF0038A8),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: Text(
            fabLabel,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        body: Column(
          children: [
            Container(
              color: const Color(0xFF0038A8),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            headerTitle,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 19,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'My Listings',
                          onPressed: _openMyListings,
                          color: Colors.white,
                          icon: const Icon(Icons.inventory_2_outlined),
                        ),
                        IconButton(
                          tooltip: 'Inbox',
                          onPressed: _openInbox,
                          color: Colors.white,
                          icon: Badge(
                            isLabelVisible: _unreadCount > 0,
                            label: Text('$_unreadCount'),
                            backgroundColor: const Color(0xFFE11D48),
                            textColor: Colors.white,
                            child: const Icon(Icons.chat_bubble_outline_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ClipRect(
              child: AnimatedAlign(
                alignment: Alignment.topCenter,
                heightFactor: (_showSearchBar ||
                        _searchCtrl.text.isNotEmpty ||
                        _loading ||
                        _error != null ||
                        _listings.isEmpty)
                    ? 1.0
                    : 0.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) {
                          if (_searchCtrl.text.isNotEmpty && !_showSearchBar) {
                            setState(() => _showSearchBar = true);
                          }
                          _debounce?.cancel();
                          _debounce = Timer(const Duration(milliseconds: 350), _load);
                        },
                        decoration: InputDecoration(
                          hintText: isBike
                              ? 'Search bike brand, model, city...'
                              : 'Search car brand, model, city...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.2),
                          ),
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                      child: Builder(
                        builder: (_) {
                          final isPriceSort =
                              _sortBy == 'price_asc' || _sortBy == 'price_desc';
                          final hasBudgetActive =
                              _budgetLabel != null || isPriceSort;
                          String? activeBudgetText;
                          if (_budgetLabel != null && _sortBy == 'price_asc') {
                            activeBudgetText = '$_budgetLabel • Low to High';
                          } else if (_budgetLabel != null &&
                              _sortBy == 'price_desc') {
                            activeBudgetText = '$_budgetLabel • High to Low';
                          } else if (_budgetLabel != null) {
                            activeBudgetText = _budgetLabel;
                          } else if (_sortBy == 'price_asc') {
                            activeBudgetText = 'Price: Low to High';
                          } else if (_sortBy == 'price_desc') {
                            activeBudgetText = 'Price: High to Low';
                          }

                          return Row(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: _showSortSheet,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _sortBy == 'nearest' ? Icons.location_on_rounded : Icons.sort_rounded,
                                        size: 14,
                                        color: const Color(0xFF0038A8),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        _sortLabel(_sortBy),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0038A8),
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF0038A8)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: _showBrandSheet,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _selectedBrand != null ? const Color(0xFFEFF6FF) : Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: _selectedBrand != null
                                          ? const Color(0xFF0038A8)
                                          : const Color(0xFFBFDBFE),
                                      width: _selectedBrand != null ? 1.2 : 1,
                                    ),
                                  ),
                                  child: _selectedBrand != null
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildBrandLogoWidget(_selectedBrand!, size: 18),
                                            const SizedBox(width: 6),
                                            Text(
                                              _selectedBrand!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            GestureDetector(
                                              onTap: () {
                                                setState(() => _selectedBrand = null);
                                                _load(forceRefresh: true);
                                              },
                                              child: const Icon(
                                                Icons.close_rounded,
                                                size: 15,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                          ],
                                        )
                                      : const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Brand',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                            SizedBox(width: 3),
                                            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF0038A8)),
                                          ],
                                        ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: _showBudgetSheet,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: hasBudgetActive ? const Color(0xFFEFF6FF) : Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: hasBudgetActive
                                          ? const Color(0xFF0038A8)
                                          : const Color(0xFFBFDBFE),
                                      width: hasBudgetActive ? 1.2 : 1,
                                    ),
                                  ),
                                  child: hasBudgetActive
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              activeBudgetText!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            GestureDetector(
                                              onTap: () {
                                                setState(() {
                                                  _minPrice = null;
                                                  _maxPrice = null;
                                                  _budgetLabel = null;
                                                  if (isPriceSort) {
                                                    _sortBy = (_buyerLat != null && _buyerLng != null)
                                                        ? 'nearest'
                                                        : 'newest';
                                                  }
                                                });
                                                _load(forceRefresh: true);
                                              },
                                              child: const Icon(
                                                Icons.close_rounded,
                                                size: 15,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                          ],
                                        )
                                      : const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Budget',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0038A8),
                                              ),
                                            ),
                                            SizedBox(width: 3),
                                            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF0038A8)),
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(forceRefresh: true),
              child: _loading
                  ? const Center(
                      child: TorqxMuscleCarLoader(
                        message: 'Loading used vehicles...',
                      ),
                    )
                  : _error != null
                      ? ListView(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  FilledButton(onPressed: _load, child: const Text('Retry')),
                                ],
                              ),
                            ),
                          ],
                        )
                      : _listings.isEmpty
                          ? ListView(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(40),
                                  child: Column(
                                    children: [
                                      Icon(
                                        isBike
                                            ? Icons.two_wheeler_rounded
                                            : Icons.directions_car_outlined,
                                        size: 52,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        isBike
                                            ? 'No used bikes listed yet'
                                            : 'No used cars listed yet',
                                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        isBike
                                            ? 'Be the first to list your used bike for free.'
                                            : 'Be the first to list your used car for free.',
                                        style: const TextStyle(color: Color(0xFF6B7280)),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              controller: _scrollCtrl,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                              itemCount: _listings.length,
                              itemBuilder: (ctx, i) => _UsedListingCard(
                                listing: _listings[i],
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => UsedVehicleDetailScreen(
                                        listingId: _listings[i].id,
                                        initialListing: _listings[i],
                                      ),
                                    ),
                                  );
                                  _load();
                                },
                              ),
                            ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class _UsedListingCard extends StatelessWidget {
  final UsedVehicleListing listing;
  final VoidCallback onTap;

  String _primaryLocationLabel(UsedVehicleListing item) {
    final loc = (item.locality ?? '').trim();
    if (loc.isNotEmpty) {
      final primary = loc.split(',').first.trim();
      if (primary.isNotEmpty) return primary;
    }
    return item.city;
  }

  const _UsedListingCard({required this.listing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hasPhotos = listing.photoUrls.isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              child: SizedBox(
                height: 190,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasPhotos)
                      CachedNetworkImage(
                        imageUrl: listing.photoUrls.first,
                        fit: BoxFit.cover,
                        memCacheWidth: 720,
                        placeholder: (_, _) => Container(color: const Color(0xFFF1F5F9)),
                        errorWidget: (_, _, _) => Container(
                          color: const Color(0xFFF1F5F9),
                          child: const Icon(Icons.directions_car, size: 48, color: Color(0xFF9CA3AF)),
                        ),
                      )
                    else
                      Container(
                        color: const Color(0xFFF1F5F9),
                        child: Icon(
                          listing.vehicleCategory == 'bike'
                              ? Icons.two_wheeler_rounded
                              : Icons.directions_car_rounded,
                          size: 56,
                          color: const Color(0xFF9CA3AF),
                        ),
                      ),
                    if ((listing.dealerLogoUrl ?? '').isNotEmpty)
                      Positioned(
                        bottom: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.95),
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x24000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: CachedNetworkImage(
                              imageUrl: listing.dealerLogoUrl!,
                              width: 22,
                              height: 22,
                              memCacheWidth: 96,
                              memCacheHeight: 96,
                              fit: BoxFit.cover,
                              errorWidget: (_, _, _) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    if (listing.photoUrls.length > 1)
                      Positioned(
                        bottom: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.photo_library_outlined, size: 12.5, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(
                                '${listing.photoUrls.length} photos',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          '${listing.mfgYear} ${listing.displayTitle}',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatUsedRupees(listing.askingPrice),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF0038A8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          '${formatKmDriven(listing.kmDriven)} • ${listing.fuelType} • ${listing.transmission}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.location_on_outlined, size: 13.5, color: Color(0xFF6B7280)),
                          const SizedBox(width: 2),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 165),
                            child: Text(
                              listing.formattedDistance != null
                                  ? '${_primaryLocationLabel(listing)} • ${listing.formattedDistance}'
                                  : _primaryLocationLabel(listing),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (listing.dealerId != null && (listing.dealershipName ?? '').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${listing.dealershipName}${listing.branchCity != null ? ' (${listing.branchCity})' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0038A8),
                          ),
                        ),
                      ),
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

class _BudgetFilterSheet extends StatefulWidget {
  final String category;
  final int? initialMinPrice;
  final int? initialMaxPrice;
  final String initialSortBy;
  final String defaultResetSort;

  const _BudgetFilterSheet({
    required this.category,
    required this.initialMinPrice,
    required this.initialMaxPrice,
    required this.initialSortBy,
    required this.defaultResetSort,
  });

  @override
  State<_BudgetFilterSheet> createState() => _BudgetFilterSheetState();
}

class _BudgetFilterSheetState extends State<_BudgetFilterSheet> {
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late String _selectedSortBy;

  @override
  void initState() {
    super.initState();
    _minController = TextEditingController(
      text: widget.initialMinPrice != null ? '${widget.initialMinPrice}' : '',
    );
    _maxController = TextEditingController(
      text: widget.initialMaxPrice != null ? '${widget.initialMaxPrice}' : '',
    );
    _selectedSortBy = widget.initialSortBy;
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  String _formatCompactRupees(int amount) {
    if (amount >= 100000) {
      final lakhs = amount / 100000;
      final str = lakhs == lakhs.roundToDouble()
          ? lakhs.toInt().toString()
          : lakhs.toStringAsFixed(1);
      return '₹${str}L';
    }
    if (amount >= 1000) {
      return '₹${(amount / 1000).round()}K';
    }
    return '₹$amount';
  }

  void _dismissWithoutApply() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(<String, dynamic>{'applied': false});
  }

  void _applyAndClose({int? minPrice, int? maxPrice, String? label}) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(<String, dynamic>{
      'applied': true,
      'minPrice': minPrice,
      'maxPrice': maxPrice,
      'label': label,
      'sortBy': _selectedSortBy,
    });
  }

  Widget _buildPriceOrderPill({
    required String label,
    required IconData icon,
    required String sortKey,
  }) {
    final isSelected = _selectedSortBy == sortKey;
    return Expanded(
      child: Material(
        color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            setState(() {
              _selectedSortBy =
                  isSelected ? widget.defaultResetSort : sortKey;
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFF0038A8)
                    : const Color(0xFFE5E7EB),
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: isSelected
                      ? const Color(0xFF0038A8)
                      : const Color(0xFF4B5563),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected
                          ? const Color(0xFF0038A8)
                          : const Color(0xFF111827),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresetCard({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? const Color(0xFF0038A8) : const Color(0xFFE5E7EB),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    color: isSelected
                        ? const Color(0xFF0038A8)
                        : const Color(0xFF111827),
                  ),
                ),
              ),
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: isSelected ? const Color(0xFF0038A8) : const Color(0xFFD1D5DB),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBike = widget.category == 'bike';
    final presets = isBike
        ? const [
            (label: 'Under ₹40,000', min: null, max: 40000),
            (label: '₹40,000 – ₹75,000', min: 40000, max: 75000),
            (label: '₹75,000 – ₹1.2 Lakh', min: 75000, max: 120000),
            (label: 'Above ₹1.2 Lakh', min: 120000, max: null),
          ]
        : const [
            (label: 'Under ₹2 Lakh', min: null, max: 200000),
            (label: '₹2 Lakh – ₹5 Lakh', min: 200000, max: 500000),
            (label: '₹5 Lakh – ₹10 Lakh', min: 500000, max: 1000000),
            (label: '₹10 Lakh – ₹15 Lakh', min: 1000000, max: 1500000),
            (label: 'Above ₹15 Lakh', min: 1500000, max: null),
          ];

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        20 + MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1D5DB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Filter by Budget',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ),
                  Material(
                    color: const Color(0xFFF3F4F6),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _dismissWithoutApply,
                      child: const SizedBox(
                        width: 32,
                        height: 32,
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'PRICE ORDER',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildPriceOrderPill(
                    label: 'Price: Low to High',
                    icon: Icons.arrow_upward_rounded,
                    sortKey: 'price_asc',
                  ),
                  const SizedBox(width: 8),
                  _buildPriceOrderPill(
                    label: 'Price: High to Low',
                    icon: Icons.arrow_downward_rounded,
                    sortKey: 'price_desc',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildPresetCard(
                label: 'Any Budget',
                isSelected: widget.initialMinPrice == null && widget.initialMaxPrice == null,
                onTap: () => _applyAndClose(),
              ),
              for (final p in presets) ...[
                const SizedBox(height: 8),
                _buildPresetCard(
                  label: p.label,
                  isSelected: widget.initialMinPrice == p.min && widget.initialMaxPrice == p.max,
                  onTap: () => _applyAndClose(
                    minPrice: p.min,
                    maxPrice: p.max,
                    label: p.label,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'CUSTOM BUDGET (₹)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _minController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Min ₹',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF9FAFB),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _maxController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Max ₹',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF9FAFB),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  final parsedMin = int.tryParse(_minController.text.trim());
                  final parsedMax = int.tryParse(_maxController.text.trim());
                  if (parsedMin == null && parsedMax == null) {
                    _applyAndClose();
                    return;
                  }
                  int? finalMin = parsedMin;
                  int? finalMax = parsedMax;
                  if (finalMin != null && finalMax != null && finalMin > finalMax) {
                    final tmp = finalMin;
                    finalMin = finalMax;
                    finalMax = tmp;
                  }
                  final String label;
                  if (finalMin != null && finalMax != null) {
                    label = '${_formatCompactRupees(finalMin)} – ${_formatCompactRupees(finalMax)}';
                  } else if (finalMin != null) {
                    label = 'Above ${_formatCompactRupees(finalMin)}';
                  } else {
                    label = 'Under ${_formatCompactRupees(finalMax!)}';
                  }
                  _applyAndClose(
                    minPrice: finalMin,
                    maxPrice: finalMax,
                    label: label,
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0038A8),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Apply Custom Budget',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
