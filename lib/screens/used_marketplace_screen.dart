import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/used_marketplace_service.dart';
import 'my_used_listings_screen.dart';
import 'sell_used_vehicle_screen.dart';
import 'used_chats_inbox_screen.dart';
import 'used_vehicle_detail_screen.dart';

class UsedMarketplaceScreen extends StatefulWidget {
  const UsedMarketplaceScreen({super.key});

  @override
  State<UsedMarketplaceScreen> createState() => UsedMarketplaceScreenState();
}

class UsedMarketplaceScreenState extends State<UsedMarketplaceScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _category = 'all'; // all | car | bike
  String _city = 'All India';
  String _sellerType = 'all'; // all | individual | dealer
  String _sort = 'newest'; // newest | price_asc | km_asc
  String? _fuelType;
  String? _transmission;
  int? _maxPrice;
  int? _minYear;

  bool _loading = true;
  String? _error;
  List<UsedVehicleListing> _listings = [];
  int _unreadCount = 0;

  static const _cities = [
    'All India',
    'Bengaluru',
    'Mumbai',
    'Delhi',
    'Hyderabad',
    'Chennai',
    'Pune',
    'Kolkata',
    'Ahmedabad',
    'Jaipur',
    'Kochi',
  ];

  @override
  void initState() {
    super.initState();
    _load();
    _loadUnreadCount();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> refresh() => _load();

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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await UsedMarketplaceService.instance.fetchListings(
        category: _category,
        city: _city,
        sellerType: _sellerType,
        fuelType: _fuelType,
        transmission: _transmission,
        maxPrice: _maxPrice,
        minYear: _minYear,
        search: _searchCtrl.text,
        sort: _sort,
      );
      if (mounted) {
        setState(() {
          _listings = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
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
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const SellUsedVehicleScreen()),
    );
    if (posted == true) {
      _load();
    }
  }

  void _pickCity() {
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Select City',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          ..._cities.map(
            (c) => ListTile(
              title: Text(c),
              trailing: c == _city ? const Icon(Icons.check, color: Color(0xFF0038A8)) : null,
              onTap: () {
                Navigator.of(context).pop();
                setState(() => _city = c);
                _load();
              },
            ),
          ),
        ],
      ),
    );
  }

  void _openAdvancedFilters() {
    String? tempFuel = _fuelType;
    String? tempTrans = _transmission;
    int? tempMaxPrice = _maxPrice;
    int? tempMinYear = _minYear;
    String tempSort = _sort;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Filter & Sort',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                const Text('Sort By', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Newest'),
                      selected: tempSort == 'newest',
                      onSelected: (_) => setModalState(() => tempSort = 'newest'),
                    ),
                    ChoiceChip(
                      label: const Text('Price: Low to High'),
                      selected: tempSort == 'price_asc',
                      onSelected: (_) => setModalState(() => tempSort = 'price_asc'),
                    ),
                    ChoiceChip(
                      label: const Text('Lowest KM'),
                      selected: tempSort == 'km_asc',
                      onSelected: (_) => setModalState(() => tempSort = 'km_asc'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Max Budget', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final entry in const {
                      null: 'Any',
                      200000: 'Under ₹2L',
                      500000: 'Under ₹5L',
                      1000000: 'Under ₹10L',
                      2000000: 'Under ₹20L',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: tempMaxPrice == entry.key,
                        onSelected: (_) => setModalState(() => tempMaxPrice = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Fuel Type', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final f in const [null, 'Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'])
                      ChoiceChip(
                        label: Text(f ?? 'Any'),
                        selected: tempFuel == f,
                        onSelected: (_) => setModalState(() => tempFuel = f),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Transmission', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in const [null, 'Manual', 'Automatic'])
                      ChoiceChip(
                        label: Text(t ?? 'Any'),
                        selected: tempTrans == t,
                        onSelected: (_) => setModalState(() => tempTrans = t),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Minimum Year', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final y in const [null, 2016, 2019, 2021, 2023])
                      ChoiceChip(
                        label: Text(y == null ? 'Any' : '$y+'),
                        selected: tempMinYear == y,
                        onSelected: (_) => setModalState(() => tempMinYear = y),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          setState(() {
                            _fuelType = null;
                            _transmission = null;
                            _maxPrice = null;
                            _minYear = null;
                            _sort = 'newest';
                          });
                          _load();
                        },
                        child: const Text('Reset'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          setState(() {
                            _fuelType = tempFuel;
                            _transmission = tempTrans;
                            _maxPrice = tempMaxPrice;
                            _minYear = tempMinYear;
                            _sort = tempSort;
                          });
                          _load();
                        },
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0038A8)),
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Used Marketplace',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
        ),
        actions: [
          IconButton(
            tooltip: 'My Listings',
            onPressed: _openMyListings,
            icon: const Icon(Icons.inventory_2_outlined),
          ),
          IconButton(
            tooltip: 'Inbox',
            onPressed: _openInbox,
            icon: Badge(
              isLabelVisible: _unreadCount > 0,
              label: Text('$_unreadCount'),
              child: const Icon(Icons.chat_bubble_outline_rounded),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openSellVehicle,
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Sell Vehicle',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 350), _load);
                    },
                    decoration: InputDecoration(
                      hintText: 'Search brand, model, city...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _pickCity,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF0038A8)),
                        const SizedBox(width: 4),
                        Text(
                          _city,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                for (final entry in const {
                  'all': 'All',
                  'car': 'Cars',
                  'bike': 'Bikes',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: _category == entry.key,
                      onSelected: (_) {
                        setState(() => _category = entry.key);
                        _load();
                      },
                    ),
                  ),
                const SizedBox(width: 4),
                for (final entry in const {
                  'all': 'All Sellers',
                  'individual': 'Direct Owner',
                  'dealer': 'Verified Dealer',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(entry.value),
                      selected: _sellerType == entry.key,
                      onSelected: (_) {
                        setState(() => _sellerType = entry.key);
                        _load();
                      },
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Filters & Sort'),
                  onPressed: _openAdvancedFilters,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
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
                              children: const [
                                Padding(
                                  padding: EdgeInsets.all(40),
                                  child: Column(
                                    children: [
                                      Icon(Icons.directions_car_outlined, size: 52, color: Color(0xFF9CA3AF)),
                                      SizedBox(height: 12),
                                      Text(
                                        'No used vehicles match your filters',
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        'Try clearing filters or be the first to list your vehicle.',
                                        style: TextStyle(color: Color(0xFF6B7280)),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                              itemCount: _listings.length,
                              itemBuilder: (ctx, i) => _UsedListingCard(
                                listing: _listings[i],
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => UsedVehicleDetailScreen(listingId: _listings[i].id),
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
    );
  }
}

class _UsedListingCard extends StatelessWidget {
  final UsedVehicleListing listing;
  final VoidCallback onTap;

  const _UsedListingCard({required this.listing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hasPhotos = listing.photoUrls.isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 190,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasPhotos)
                    PageView.builder(
                      itemCount: listing.photoUrls.length,
                      itemBuilder: (_, idx) => CachedNetworkImage(
                        imageUrl: listing.photoUrls[idx],
                        fit: BoxFit.cover,
                        placeholder: (_, _) => Container(color: const Color(0xFFE5E7EB)),
                        errorWidget: (_, _, _) => Container(
                          color: const Color(0xFFE5E7EB),
                          child: const Icon(Icons.directions_car, size: 48, color: Color(0xFF9CA3AF)),
                        ),
                      ),
                    )
                  else
                    Container(
                      color: const Color(0xFFE5E7EB),
                      child: Icon(
                        listing.vehicleCategory == 'bike'
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_rounded,
                        size: 56,
                        color: const Color(0xFF9CA3AF),
                      ),
                    ),
                  if (listing.isPlateVerified)
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_rounded, size: 14, color: Color(0xFF34D399)),
                            SizedBox(width: 4),
                            Text(
                              'Verified Plate',
                              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (listing.photoUrls.length > 1)
                    Positioned(
                      bottom: 8,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${listing.photoUrls.length} photos',
                          style: const TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${listing.mfgYear} ${listing.displayTitle}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatUsedRupees(listing.askingPrice),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF0038A8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${formatKmDriven(listing.kmDriven)} • ${listing.fuelType} • ${listing.transmission}',
                    style: const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: listing.isDealer
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          listing.isDealer
                              ? 'Verified Dealer • ${listing.dealershipName ?? ''}${listing.branchCity != null ? ' (${listing.branchCity})' : ''}'
                              : 'Direct Owner',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: listing.isDealer
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFF047857),
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Icon(Icons.location_on_outlined, size: 14, color: Color(0xFF6B7280)),
                      const SizedBox(width: 2),
                      Text(
                        listing.locality != null && listing.locality!.isNotEmpty
                            ? '${listing.locality}, ${listing.city}'
                            : listing.city,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
