import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/catalog_models.dart';
import '../services/active_visits_service.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/ev_socket_icon.dart';
import '../widgets/torqx_app_drawer.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'brand_explorer_screen.dart';
import 'compare_screen.dart';
import 'ev_charging_screen.dart';
import 'trip_planner_screen.dart';
import 'filtered_vehicles_screen.dart';
import 'model_detail_screen.dart';
import 'vehicle_filter_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSosTab;
  final ValueChanged<String>? onCategoryChanged;

  const HomeScreen({
    super.key,
    required this.onOpenSosTab,
    this.onCategoryChanged,
  });

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  String _category = 'car';
  String _launchTabLabel = 'Popular';
  String _fuelTabLabel = 'Best Mileage';

  HomeFeedData? _feed;
  List<CatalogBrand> _topBrands = const [];
  List<CatalogModel> _recentVehicles = const [];
  List<VehicleComparisonPair> _dailyComparisons = const [];
  bool _loading = true;

  int _popularFilterTabIndex = 0;
  String _popularFilterPill = 'SUV';
  List<CatalogModel> _popularPreviewModels = const [];
  bool _loadingPopularPreview = false;
  int _popularPreviewReqSeq = 0;
  bool _hasBikeCng = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _showSearchBar = true;
  List<CatalogModel>? _searchResults;
  List<ActiveVisit> _activeVisits = const [];

  bool get hasActiveSearchOrFilter =>
      _searchController.text.trim().isNotEmpty || _searchFocusNode.hasFocus;

  void clearSearchAndReset() {
    _searchController.clear();
    _searchFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    if (mounted) {
      setState(() => _searchResults = null);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    CatalogDbService.instance.syncVersion.addListener(_onCatalogSynced);
    CatalogDbService.instance.recentVersion.addListener(_loadRecentVehicles);
    AuthService.instance.currentUserNotifier.addListener(_onAuthOrVisitsChanged);
    ActiveVisitsService.instance.visitsVersion.addListener(_onAuthOrVisitsChanged);
    _loadFeed();
    refreshActiveVisits();
    // Immediate background sync on cold launch without blocking UI
    CatalogDbService.instance.syncFromServer(force: true);
  }

  void _onAuthOrVisitsChanged() {
    refreshActiveVisits();
  }

  Future<void> refreshActiveVisits() async {
    final user = AuthService.instance.currentUserNotifier.value;
    if (user == null) {
      if (mounted && _activeVisits.isNotEmpty) {
        setState(() => _activeVisits = const []);
      }
      return;
    }
    final visits = await ActiveVisitsService.instance.fetchActiveVisits();
    if (mounted) {
      setState(() => _activeVisits = visits);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (_searchController.text.isNotEmpty ||
        _searchFocusNode.hasFocus ||
        pos.pixels <= 12) {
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

  void _onCatalogSynced() {
    if (mounted) {
      _loadFeed();
    }
  }

  Future<void> _loadRecentVehicles() async {
    final recent =
        await CatalogDbService.instance.getRecentVehicles(category: _category);
    if (!mounted) return;
    setState(() => _recentVehicles = recent);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      CatalogDbService.instance.syncFromServer();
      refreshActiveVisits();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    CatalogDbService.instance.syncVersion.removeListener(_onCatalogSynced);
    CatalogDbService.instance.recentVersion.removeListener(_loadRecentVehicles);
    AuthService.instance.currentUserNotifier.removeListener(_onAuthOrVisitsChanged);
    ActiveVisitsService.instance.visitsVersion.removeListener(_onAuthOrVisitsChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadFeed() async {
    final results = await Future.wait([
      CatalogDbService.instance.getHomeFeed(category: _category),
      CatalogDbService.instance.getBrands(category: _category),
      CatalogDbService.instance.getRecentVehicles(category: _category),
      CatalogDbService.instance.hasBikeFuel('CNG'),
      CatalogDbService.instance
          .getDailyComparisonPairs(category: _category, limit: 8),
    ]);
    if (!mounted) return;
    setState(() {
      _feed = results[0] as HomeFeedData;
      _topBrands = (results[1] as List<CatalogBrand>).take(8).toList();
      _recentVehicles = results[2] as List<CatalogModel>;
      _hasBikeCng = results[3] as bool;
      _dailyComparisons = results[4] as List<VehicleComparisonPair>;
      _loading = false;
    });
    _loadPopularPreview();
  }

  Future<void> _onSearchChanged(String value) async {
    final q = value.trim();
    if (q.isNotEmpty && !_showSearchBar) {
      setState(() => _showSearchBar = true);
    }
    if (q.isEmpty) {
      setState(() => _searchResults = null);
      return;
    }
    final hits = await CatalogDbService.instance.searchModels(
      query: q,
      category: _category,
      limit: 20,
    );
    if (!mounted) return;
    setState(() => _searchResults = hits);
  }

  void _switchCategory(String cat) {
    if (_category == cat) return;
    setState(() {
      _category = cat;
      _loading = true;
      _showSearchBar = true;
      _searchController.clear();
      _searchResults = null;
      _popularFilterTabIndex = 0;
      _popularFilterPill = cat == 'bike' ? 'Scooter' : 'SUV';
      _popularPreviewModels = const [];
      _dailyComparisons = const [];
    });
    widget.onCategoryChanged?.call(cat);
    _loadFeed();
  }

  Future<void> _openDetail(CatalogModel model) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ModelDetailScreen(slug: model.slug, initialModel: model),
      ),
    );
    if (mounted) {
      await _loadRecentVehicles();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCars = _category == 'car';

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      drawer: TorqXAppDrawer(onOpenSosTab: widget.onOpenSosTab),
      appBar: TorqXBrandHeader(
        showBrandLogo: true,
        showDrawerButton: true,
        showBackButton: false,
        trailing: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CategoryPill(
                label: 'Cars',
                selected: isCars,
                onTap: () => _switchCategory('car'),
              ),
              _CategoryPill(
                label: 'Bikes',
                selected: !isCars,
                onTap: () => _switchCategory('bike'),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          ClipRect(
            child: AnimatedAlign(
              alignment: Alignment.topCenter,
              heightFactor: (_showSearchBar ||
                      _searchController.text.isNotEmpty ||
                      _searchResults != null ||
                      (_loading && _feed == null))
                  ? 1.0
                  : 0.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: _buildSearchBar(),
            ),
          ),
          Expanded(
            child: _searchResults != null
                ? _buildSearchResults(theme)
                : _loading && _feed == null
                    ? const Center(
                        child: TorqxMuscleCarLoader(
                          message: 'Loading cars & bikes...',
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          await CatalogDbService.instance.syncFromServer();
                          await _loadFeed();
                          await refreshActiveVisits();
                        },
                        child: ListView(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 28),
                          children: [
                            _buildSosBanner(),
                            if (AuthService.instance.currentUserNotifier.value != null &&
                                _activeVisits.isNotEmpty)
                              _buildActiveServiceCards(),
                            const SizedBox(height: 16),
                            _buildRecentlyViewedSection(),
                            _buildNewVehiclesSection(theme, isCars),
                            const SizedBox(height: 20),
                            _buildFuelTypeSection(theme, isCars),
                            const SizedBox(height: 20),
                            _buildBrowseByBrandSection(theme),
                            const SizedBox(height: 20),
                            _buildExplorePopularFiltersSection(isCars),
                            _buildDailyCompareSection(isCars),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  static const BoxShadow _cardShadow = BoxShadow(
    color: Color(0x0A000000),
    blurRadius: 12,
    offset: Offset(0, 3),
  );

  Widget _buildSectionHeader(String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: Color(0xFF111827),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5E7EB)),
          boxShadow: const [_cardShadow],
        ),
        child: TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          onChanged: _onSearchChanged,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Color(0xFF111827),
          ),
          decoration: InputDecoration(
            hintText: 'Search cars, bikes, or breakdown help...',
            hintStyle: const TextStyle(
              color: Color(0xFF6B7280),
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF0038A8),
              size: 20,
            ),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    onPressed: () {
                      _searchController.clear();
                      _onSearchChanged('');
                    },
                  )
                : null,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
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
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  int _visitStepIndex(String status) {
    final s = status.trim().toLowerCase();
    if (s.contains('deliver') || s.contains('complet')) return 3;
    if (s.contains('ready')) return 2;
    if (s.contains('progress') || s.contains('diagnos')) return 1;
    return 0;
  }

  Widget _buildActiveServiceCards() {
    const steps = [
      'Waiting for Garage',
      'In Progress',
      'Ready for Pickup',
      'Delivered',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: _activeVisits.map((visit) {
          final currentStep = _visitStepIndex(visit.status);
          final showBill = (currentStep >= 2) && visit.billTotal != null;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE5E7EB)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.build_circle_outlined,
                        color: Color(0xFF0038A8),
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            visit.garageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            visit.vehicleNumber,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (showBill)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '₹${visit.billTotal!.toStringAsFixed(visit.billTotal! % 1 == 0 ? 0 : 2)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0038A8),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: List.generate(steps.length, (idx) {
                    final done = idx <= currentStep;
                    final isCurrent = idx == currentStep;
                    return Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: done
                                      ? const Color(0xFF0038A8)
                                      : const Color(0xFFD1D5DB),
                                ),
                              ),
                              if (idx < steps.length - 1)
                                Expanded(
                                  child: Container(
                                    height: 2.5,
                                    color: idx < currentStep
                                        ? const Color(0xFF0038A8)
                                        : const Color(0xFFE5E7EB),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              steps[idx],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: isCurrent
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: done
                                    ? const Color(0xFF0038A8)
                                    : const Color(0xFF9CA3AF),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSosBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
          Expanded(
            child: _buildQuickActionTile(
              title: 'SOS Garages',
              subtitle: 'Breakdown Help ›',
              cardColor: const Color(0xFFE11D48),
              shadowColor: const Color(0x33E11D48),
              iconBg: Colors.white.withValues(alpha: 0.22),
              icon: const Icon(
                Icons.car_repair_rounded,
                color: Colors.white,
                size: 18,
              ),
              onTap: widget.onOpenSosTab,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildQuickActionTile(
              title: 'EV Charging',
              subtitle: 'Stations Nearby ›',
              cardColor: const Color(0xFF059669),
              shadowColor: const Color(0x33059669),
              iconBg: Colors.white.withValues(alpha: 0.22),
              icon: const EvSocketIcon(
                size: 19,
                color: Colors.white,
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const EvChargingScreen(),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _buildQuickActionTile(
        title: 'Trip Planner & Fuel / EV Cost',
        subtitle: 'Route Map, State Fuel & EV Calculator ›',
        cardColor: const Color(0xFF0038A8),
        shadowColor: const Color(0x330038A8),
        iconBg: Colors.white.withValues(alpha: 0.22),
        icon: const Icon(
          Icons.route_rounded,
          color: Colors.white,
          size: 18,
        ),
        onTap: () async {
          if (!await AuthService.instance.isSignedIn()) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please sign in to use Trip Planner'),
              ),
            );
            final ok = await AuthService.instance.ensureSignedIn(context);
            if (!ok || !mounted) return;
          }
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const TripPlannerScreen(),
            ),
          );
        },
      ),
    ],
  ),
);
}

  Widget _buildQuickActionTile({
    required String title,
    required String subtitle,
    required Color cardColor,
    required Color shadowColor,
    required Color iconBg,
    required Widget icon,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: icon,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecentlyViewedSection() {
    if (_recentVehicles.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          'Recently Viewed',
          trailing: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              await CatalogDbService.instance
                  .clearRecentVehicles(category: _category);
              if (!mounted) return;
              setState(() => _recentVehicles = const []);
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'Clear',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalSnapCarousel(_recentVehicles, showMileage: false),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildNewVehiclesSection(ThemeData theme, bool isCars) {
    final feed = _feed;
    final tabs = <({String label, List<CatalogModel> items})>[
      if (feed != null && feed.popular.isNotEmpty)
        (label: 'Popular', items: feed.popular),
      if (feed != null && feed.latest.isNotEmpty)
        (label: 'Latest', items: feed.latest),
      if (feed != null && feed.upcoming.isNotEmpty)
        (label: 'Upcoming', items: feed.upcoming),
    ];

    return _buildTabbedVehicleSection(
      theme: theme,
      title: isCars ? 'New Cars in India' : 'New Bikes in India',
      tabs: tabs,
      selectedLabel: _launchTabLabel,
      onSelectLabel: (label) => setState(() => _launchTabLabel = label),
      showMileage: false,
    );
  }

  Widget _buildFuelTypeSection(ThemeData theme, bool isCars) {
    final feed = _feed;
    final tabs = <({String label, List<CatalogModel> items})>[
      if (feed != null && feed.bestMileage.isNotEmpty)
        (label: 'Best Mileage', items: feed.bestMileage),
      if (feed != null && feed.electric.isNotEmpty)
        (label: 'Electric', items: feed.electric),
      if (feed != null && feed.cng.isNotEmpty)
        (label: 'CNG', items: feed.cng),
      if (feed != null && feed.hybrid.isNotEmpty)
        (label: 'Hybrid', items: feed.hybrid),
    ];

    return _buildTabbedVehicleSection(
      theme: theme,
      title: isCars ? 'New Cars By Fuel Type' : 'New Bikes By Fuel Type',
      tabs: tabs,
      selectedLabel: _fuelTabLabel,
      onSelectLabel: (label) => setState(() => _fuelTabLabel = label),
      showMileage: true,
    );
  }

  Widget _buildTabbedVehicleSection({
    required ThemeData theme,
    required String title,
    required List<({String label, List<CatalogModel> items})> tabs,
    required String selectedLabel,
    required ValueChanged<String> onSelectLabel,
    required bool showMileage,
  }) {
    if (tabs.isEmpty) return const SizedBox.shrink();
    final matchedIdx = tabs.indexWhere((t) => t.label == selectedLabel);
    final safeIndex = matchedIdx >= 0 ? matchedIdx : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(title),
        const SizedBox(height: 8),
        _TabStrip(
          labels: tabs.map((t) => t.label).toList(),
          selectedIndex: safeIndex,
          onSelect: (idx) => onSelectLabel(tabs[idx].label),
        ),
        const SizedBox(height: 10),
        _buildHorizontalSnapCarousel(
          tabs[safeIndex].items,
          showMileage: showMileage,
        ),
      ],
    );
  }

  static const List<({String label, double min, double max})>
      _carPopularBudgets = [
    (label: 'Under 7 Lakh', min: 0.0, max: 7.0),
    (label: '7 to 10 Lakh', min: 7.0, max: 10.0),
    (label: '10 to 15 Lakh', min: 10.0, max: 15.0),
    (label: '15 to 20 Lakh', min: 15.0, max: 20.0),
    (label: 'Above 20 Lakh', min: 20.0, max: 9999.0),
  ];

  static const List<({String label, double min, double max})>
      _bikePopularBudgets = [
    (label: 'Under 80K', min: 0.0, max: 0.8),
    (label: '80K to 1.2 Lakh', min: 0.8, max: 1.2),
    (label: '1.2 to 2 Lakh', min: 1.2, max: 2.0),
    (label: '2 to 4 Lakh', min: 2.0, max: 4.0),
    (label: 'Above 4 Lakh', min: 4.0, max: 9999.0),
  ];

  List<String> _popularPillsForTab(int tabIndex, bool isCars) {
    switch (tabIndex) {
      case 0:
        return isCars
            ? const ['SUV', 'Sedan', 'Hatchback', 'MUV/MPV', 'Coupe']
            : const ['Scooter', 'Commuter', 'Sports', 'Cruiser', 'Adventure'];
      case 1:
        return (isCars ? _carPopularBudgets : _bikePopularBudgets)
            .map((e) => e.label)
            .toList();
      default:
        return isCars
            ? const ['Petrol', 'Diesel', 'Electric', 'CNG', 'Hybrid']
            : <String>['Petrol', 'Electric', if (_hasBikeCng) 'CNG'];
    }
  }

  VehicleFilterCriteria _buildCriteriaForPopularFilter(
    String category,
    int tabIndex,
    String pill,
  ) {
    final isCars = category != 'bike';
    switch (tabIndex) {
      case 0:
        return VehicleFilterCriteria(category: category, bodyStyle: pill);
      case 1:
        final budgets = isCars ? _carPopularBudgets : _bikePopularBudgets;
        final matched = budgets.firstWhere(
          (b) => b.label == pill,
          orElse: () => budgets.first,
        );
        return VehicleFilterCriteria(
          category: category,
          budgetLabel: matched.label,
          minBudgetLakh: matched.min,
          maxBudgetLakh: matched.max,
        );
      default:
        return VehicleFilterCriteria(category: category, fuel: pill);
    }
  }

  Future<void> _loadPopularPreview() async {
    final seq = ++_popularPreviewReqSeq;
    setState(() => _loadingPopularPreview = true);
    final criteria = _buildCriteriaForPopularFilter(
      _category,
      _popularFilterTabIndex,
      _popularFilterPill,
    );
    final matches =
        await CatalogDbService.instance.filterVehiclesWithFeatures(criteria);
    if (!mounted || seq != _popularPreviewReqSeq) return;
    setState(() {
      _popularPreviewModels = matches.take(3).map((e) => e.model).toList();
      _loadingPopularPreview = false;
    });
  }

  String _ctaLabelForPopularFilter(bool isCars, int tabIndex, String pill) {
    final noun = isCars ? 'Cars' : 'Bikes';
    switch (tabIndex) {
      case 0:
        return 'View All $pill $noun';
      case 1:
        if (pill.startsWith('Under ')) {
          return 'View All $noun under ${pill.substring(6)}';
        }
        if (pill.startsWith('Above ')) {
          return 'View All $noun above ${pill.substring(6)}';
        }
        return 'View All $noun $pill';
      default:
        return 'View All $pill $noun';
    }
  }

  Widget _buildExplorePopularFiltersSection(bool isCars) {
    const accentColor = Color(0xFF0038A8);
    final tabs = <({String label, IconData icon})>[
      (
        label: 'Body Type',
        icon: isCars
            ? Icons.directions_car_outlined
            : Icons.two_wheeler_outlined,
      ),
      (label: 'Budget', icon: Icons.currency_rupee_rounded),
      (label: 'Fuel Type', icon: Icons.local_gas_station_outlined),
    ];

    final pills = _popularPillsForTab(_popularFilterTabIndex, isCars);
    final activePill =
        pills.contains(_popularFilterPill) ? _popularFilterPill : pills.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          'Explore By Popular Filters',
          trailing: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => VehicleFilterScreen(
                      initialCriteria: VehicleFilterCriteria(
                        category: _category,
                      ),
                    ),
                  ),
                );
              },
              child: Ink(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [_cardShadow],
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 14,
                      color: accentColor,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'All Filters',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: List.generate(tabs.length, (idx) {
              final tab = tabs[idx];
              final active = _popularFilterTabIndex == idx;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (_popularFilterTabIndex == idx) return;
                    final nextPills = _popularPillsForTab(idx, isCars);
                    setState(() {
                      _popularFilterTabIndex = idx;
                      _popularFilterPill = nextPills.first;
                    });
                    _loadPopularPreview();
                  },
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              tab.icon,
                              size: 16,
                              color: active
                                  ? accentColor
                                  : const Color(0xFF6B7280),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                tab.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: active
                                      ? accentColor
                                      : const Color(0xFF6B7280),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: active ? 2.5 : 1,
                        color: active ? accentColor : const Color(0xFFD1D5DB),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: pills.map((pill) {
              final selected = activePill == pill;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () {
                    if (_popularFilterPill == pill) return;
                    setState(() => _popularFilterPill = pill);
                    _loadPopularPreview();
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? accentColor : Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: selected
                          ? null
                          : Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Text(
                      pill,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : const Color(0xFF374151),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [_cardShadow],
            ),
            child: Column(
              children: [
                if (_loadingPopularPreview && _popularPreviewModels.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: TorqxMuscleCarLoader(
                        height: 76,
                        message: 'Loading vehicles...',
                      ),
                    ),
                  )
                else if (_popularPreviewModels.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                    child: Text(
                      'No matching vehicles found for this filter.',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  )
                else
                  ...List.generate(_popularPreviewModels.length, (idx) {
                    final item = _popularPreviewModels[idx];
                    return Column(
                      children: [
                        if (idx > 0)
                          const Divider(height: 1, color: Color(0xFFF3F4F6)),
                        InkWell(
                          borderRadius: BorderRadius.vertical(
                            top: idx == 0
                                ? const Radius.circular(16)
                                : Radius.zero,
                          ),
                          onTap: () => _openDetail(item),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 92,
                                  height: 56,
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: CachedNetworkImage(
                                    imageUrl: item.cardImageUrl,
                                    fit: BoxFit.contain,
                                    placeholder: (_, _) => const Center(
                                      child: TorqxMuscleCarLoader(
                                        compact: true,
                                        height: 32,
                                      ),
                                    ),
                                    errorWidget: (_, _, _) => Icon(
                                      item.vehicleCategory == 'bike'
                                          ? Icons.two_wheeler_rounded
                                          : Icons.directions_car_rounded,
                                      size: 28,
                                      color: Colors.grey.shade400,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      if (item.startingPriceLakh > 0) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          PriceFormatter.formatLakhRange(
                                            item.startingPriceLakh,
                                            item.maxPriceLakh,
                                          ).replaceFirst('Rs. ', '₹'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: accentColor,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: Color(0xFF9CA3AF),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                InkWell(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(16),
                  ),
                  onTap: () {
                    final criteria = _buildCriteriaForPopularFilter(
                      _category,
                      _popularFilterTabIndex,
                      activePill,
                    );
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FilteredVehiclesScreen(
                          initialCriteria: criteria,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            _ctaLabelForPopularFilter(
                              isCars,
                              _popularFilterTabIndex,
                              activePill,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: accentColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 15,
                          color: accentColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDailyCompareSection(bool isCars) {
    if (_dailyComparisons.isEmpty) {
      return const SizedBox.shrink();
    }

    const accentColor = Color(0xFF0038A8);
    final sectionTitle = isCars ? 'Compare Cars' : 'Compare Bikes';

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            sectionTitle,
            trailing: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CompareScreen(
                      category: _category,
                      scrollToPopular: true,
                      showBackButton: true,
                    ),
                  ),
                );
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  'More ›',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accentColor,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 214,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _dailyComparisons.length,
              itemBuilder: (context, index) {
                final pair = _dailyComparisons[index];
                return Container(
                  width: 292,
                  margin: EdgeInsets.only(
                    right: index == _dailyComparisons.length - 1 ? 0 : 12,
                  ),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CompareScreen(
                              category: _category,
                              initialLeft: pair.left,
                              initialRight: pair.right,
                              showBackButton: true,
                            ),
                          ),
                        );
                      },
                      child: Ink(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: const [_cardShadow],
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _buildCompareCardVehicle(pair.left),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 104,
                                        color: const Color(0xFFF3F4F6),
                                      ),
                                      Expanded(
                                        child: _buildCompareCardVehicle(pair.right),
                                      ),
                                    ],
                                  ),
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF3F4F6),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Text(
                                      'VS',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF374151),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                sectionTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareCardVehicle(CatalogModel m) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 68,
            width: double.infinity,
            child: CachedNetworkImage(
              imageUrl: m.cardImageUrl,
              fit: BoxFit.contain,
              errorWidget: (_, _, _) => Icon(
                m.vehicleCategory == 'bike'
                    ? Icons.two_wheeler_rounded
                    : Icons.directions_car_rounded,
                size: 32,
                color: Colors.grey.shade400,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            m.brand,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF6B7280),
            ),
          ),
          Text(
            m.modelName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          if (m.startingPriceLakh > 0) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                Flexible(
                  child: Text(
                    PriceFormatter.formatLakh(m.startingPriceLakh)
                        .replaceFirst('Rs. ', '₹'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0038A8),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                const Text(
                  'onwards',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBrowseByBrandSection(ThemeData theme) {
    if (_topBrands.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          'Browse by Brand',
          trailing: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => BrandExplorerScreen(category: _category),
                ),
              );
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'View All ›',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0038A8),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [_cardShadow],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  crossAxisSpacing: 0,
                  mainAxisSpacing: 0,
                  childAspectRatio: 0.96,
                ),
                itemCount: _topBrands.length,
                itemBuilder: (context, index) {
                  final brand = _topBrands[index];
                  final showRightBorder = index % 4 != 3;
                  final totalRows = (_topBrands.length / 4).ceil();
                  final currentRow = index ~/ 4;
                  final showBottomBorder = currentRow < totalRows - 1;

                  return InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => BrandModelsScreen(
                            brand: brand,
                            category: _category,
                          ),
                        ),
                      );
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          right: showRightBorder
                              ? const BorderSide(color: Color(0xFFF3F4F6))
                              : BorderSide.none,
                          bottom: showBottomBorder
                              ? const BorderSide(color: Color(0xFFF3F4F6))
                              : BorderSide.none,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              height: 34,
                              width: 52,
                              child: brand.logoUrl.trim().isEmpty
                                  ? _buildBrandMonogram(brand.brand)
                                  : CachedNetworkImage(
                                      imageUrl: brand.logoUrl,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) =>
                                          _buildBrandMonogram(brand.brand),
                                    ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              brand.brand,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 11.5,
                                color: Color(0xFF111827),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBrandMonogram(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'[\s-]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final initials = parts.isEmpty
        ? 'TX'
        : parts.length >= 2
            ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
            : (parts[0].length >= 2
                ? parts[0].substring(0, 2).toUpperCase()
                : parts[0][0].toUpperCase());

    return Center(
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF3F4F6),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Text(
          initials,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
      ),
    );
  }

  Widget _buildHorizontalSnapCarousel(
    List<CatalogModel> models, {
    required bool showMileage,
  }) {
    if (models.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'No vehicles in this category yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
      );
    }

    return SizedBox(
      height: showMileage ? 196 : 168,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: models.length,
        itemBuilder: (context, index) {
          final model = models[index];
          final displayPrice = model.formattedPrice.replaceFirst('Rs. ', '₹');
          return Container(
            width: 162,
            margin: EdgeInsets.only(right: index == models.length - 1 ? 0 : 12),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _openDetail(model),
                child: Ink(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFECEEF2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 92,
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF8F9FB),
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(18),
                          ),
                        ),
                        child: CachedNetworkImage(
                          imageUrl: model.cardImageUrl,
                          fit: BoxFit.contain,
                          placeholder: (_, _) => const Center(
                            child: TorqxMuscleCarLoader(
                              compact: true,
                              height: 36,
                            ),
                          ),
                          errorWidget: (_, _, _) => Icon(
                            model.vehicleCategory == 'bike'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_rounded,
                            size: 32,
                            color: Colors.grey.shade400,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              model.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                letterSpacing: -0.2,
                                color: Color(0xFF111827),
                              ),
                            ),
                            if (model.startingPriceLakh > 0) ...[
                              const SizedBox(height: 3),
                              Text(
                                displayPrice,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF0038A8),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                            if (showMileage &&
                                model.bestMileageDisplay != null &&
                                model.bestMileageDisplay!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.local_gas_station_rounded,
                                      size: 12,
                                      color: Color(0xFF15803D),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        model.bestMileageDisplay!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFF15803D),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchResults(ThemeData theme) {
    final results = _searchResults ?? const <CatalogModel>[];
    final queryLower = _searchController.text.toLowerCase();
    final showBreakdownShortcut = queryLower.contains('breakdown') ||
        queryLower.contains('sos') ||
        queryLower.contains('garage') ||
        queryLower.contains('repair');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (showBreakdownShortcut) ...[
          _buildSosBanner(),
          const SizedBox(height: 16),
        ],
        Text(
          '${results.length} matching ${_category == 'bike' ? 'bikes' : 'cars'}',
          style: theme.textTheme.titleSmall?.copyWith(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 8),
        ...results.map(
          (m) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [_cardShadow],
            ),
            child: Material(
              color: Colors.transparent,
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                leading: Container(
                  width: 68,
                  height: 46,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: CachedNetworkImage(
                    imageUrl: m.cardImageUrl,
                    fit: BoxFit.contain,
                    errorWidget: (_, _, _) => const Icon(
                      Icons.directions_car_rounded,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ),
                    if (m.isDiscontinued)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          m.discontinuedLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                      ),
                  ],
                ),
                subtitle: (m.startingPriceLakh > 0 ||
                        (m.bestMileageDisplay != null &&
                            m.bestMileageDisplay!.isNotEmpty))
                    ? Text(
                        [
                          if (m.startingPriceLakh > 0)
                            m.formattedPrice.replaceFirst('Rs. ', '₹'),
                          if (m.bestMileageDisplay != null &&
                              m.bestMileageDisplay!.isNotEmpty)
                            m.bestMileageDisplay!,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0038A8),
                        ),
                      )
                    : null,
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9CA3AF),
                ),
                onTap: () => _openDetail(m),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? const Color(0xFF0038A8)
                : Colors.white,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const _TabStrip({
    required this.labels,
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final active = index == selectedIndex;
          return GestureDetector(
            onTap: () => onSelect(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: active ? const Color(0xFF0038A8) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: active
                      ? const Color(0xFF0038A8)
                      : const Color(0xFFE5E7EB),
                ),
              ),
              child: Center(
                child: Text(
                  labels[index],
                  style: TextStyle(
                    color: active ? Colors.white : const Color(0xFF374151),
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
