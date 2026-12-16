import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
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

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load();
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
      _load();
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

  Future<void> _load({bool forceRefresh = false}) async {
    final isDefaultUnfiltered = _searchCtrl.text.trim().isEmpty;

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
        setState(() {
          if (_listings.isEmpty) {
            _error = e.toString().replaceFirst('Exception: ', '');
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
      case 'price_asc':
        return 'Price: Low to High';
      case 'price_desc':
        return 'Price: High to Low';
      case 'km_asc':
        return 'Lowest KM';
      case 'newest':
      default:
        return 'Newest';
    }
  }

  Future<void> _showSortSheet() async {
    const options = [
      (key: 'nearest', label: 'Nearest First', icon: Icons.location_on_outlined),
      (key: 'newest', label: 'Newest', icon: Icons.schedule_rounded),
      (key: 'price_asc', label: 'Price: Low to High', icon: Icons.arrow_upward_rounded),
      (key: 'price_desc', label: 'Price: High to Low', icon: Icons.arrow_downward_rounded),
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
                    color: _sortBy == opt.key ? const Color(0xFF0038A8) : const Color(0xFF4B5563),
                  ),
                  title: Text(
                    opt.label,
                    style: TextStyle(
                      fontWeight: _sortBy == opt.key ? FontWeight.w800 : FontWeight.w500,
                      color: _sortBy == opt.key ? const Color(0xFF0038A8) : const Color(0xFF111827),
                    ),
                  ),
                  trailing: _sortBy == opt.key
                      ? const Icon(Icons.check_rounded, color: Color(0xFF0038A8))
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
                child: Padding(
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
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: _showSortSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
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
                            color: Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(width: 3),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Color(0xFF6B7280)),
                      ],
                    ),
                  ),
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
                            color: Color(0xFF1D4ED8),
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
