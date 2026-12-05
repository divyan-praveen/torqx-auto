import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import 'brand_explorer_screen.dart';
import 'filtered_vehicles_screen.dart';
import 'model_detail_screen.dart';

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
  bool _loading = true;

  int _finderTabIndex = 0;
  VehicleFilterCriteria _finderCriteria =
      const VehicleFilterCriteria(category: 'car');
  int _finderMatchCount = 0;
  bool _hasBikeCng = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  List<CatalogModel>? _searchResults;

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
    CatalogDbService.instance.syncVersion.addListener(_onCatalogSynced);
    CatalogDbService.instance.recentVersion.addListener(_loadRecentVehicles);
    _loadFeed();
    // Immediate background sync on cold launch without blocking UI
    CatalogDbService.instance.syncFromServer(force: true);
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
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CatalogDbService.instance.syncVersion.removeListener(_onCatalogSynced);
    CatalogDbService.instance.recentVersion.removeListener(_loadRecentVehicles);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadFeed() async {
    final results = await Future.wait([
      CatalogDbService.instance.getHomeFeed(category: _category),
      CatalogDbService.instance.getBrands(category: _category),
      CatalogDbService.instance.getRecentVehicles(category: _category),
      CatalogDbService.instance.countFilteredVehicles(_finderCriteria),
      CatalogDbService.instance.hasBikeFuel('CNG'),
    ]);
    if (!mounted) return;
    setState(() {
      _feed = results[0] as HomeFeedData;
      _topBrands = (results[1] as List<CatalogBrand>).take(8).toList();
      _recentVehicles = results[2] as List<CatalogModel>;
      _finderMatchCount = results[3] as int;
      _hasBikeCng = results[4] as bool;
      _loading = false;
    });
  }

  Future<void> _refreshFinderCount() async {
    final count =
        await CatalogDbService.instance.countFilteredVehicles(_finderCriteria);
    if (!mounted) return;
    setState(() => _finderMatchCount = count);
  }

  Future<void> _onSearchChanged(String value) async {
    final q = value.trim();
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
      _searchController.clear();
      _searchResults = null;
      _finderTabIndex = 0;
      _finderCriteria = VehicleFilterCriteria(category: cat);
      _finderMatchCount = 0;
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
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(theme, isCars),
            Expanded(
              child: _searchResults != null
                  ? _buildSearchResults(theme)
                  : _loading && _feed == null
                      ? const Center(child: CircularProgressIndicator())
                      : RefreshIndicator(
                          onRefresh: () async {
                            await CatalogDbService.instance.syncFromServer();
                            await _loadFeed();
                          },
                          child: ListView(
                            padding: const EdgeInsets.only(bottom: 24),
                            children: [
                              _buildSosBanner(),
                              const SizedBox(height: 18),
                              _buildRecentlyViewedSection(),
                              _buildNewVehiclesSection(theme, isCars),
                              const SizedBox(height: 22),
                              _buildFuelTypeSection(theme, isCars),
                              const SizedBox(height: 22),
                              _buildQuickFinderSection(isCars),
                              const SizedBox(height: 22),
                              _buildBrowseByBrandSection(theme),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, bool isCars) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0038A8),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.directions_car_filled_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'TorqX Auto',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(24),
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
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Search cars, bikes, or breakdown help...',
              hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              prefixIcon: const Icon(Icons.search, color: Color(0xFF0038A8)),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFFF1F5F9),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSosBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: InkWell(
        onTap: widget.onOpenSosTab,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE11D48), Color(0xFFBE123C)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFE11D48).withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.car_repair_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Vehicle Breakdown?',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Find Verified Garages Nearby',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 18),
            ],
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Recently Viewed',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111827),
                ),
              ),
              GestureDetector(
                onTap: () async {
                  await CatalogDbService.instance
                      .clearRecentVehicles(category: _category);
                  if (!mounted) return;
                  setState(() => _recentVehicles = const []);
                },
                child: const Text(
                  'Clear',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _buildHorizontalSnapCarousel(_recentVehicles, showMileage: false),
        const SizedBox(height: 18),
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
        ),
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

  Widget _buildQuickFinderSection(bool isCars) {
    final tabLabels = <String>[
      'Budget',
      'Body Style',
      'Fuel',
      isCars ? 'Gear & Seats' : 'Gear & CC',
    ];

    const carBudgets = <({String label, double min, double max})>[
      (label: 'Under ₹6L', min: 0.0, max: 6.0),
      (label: '₹6L – ₹10L', min: 6.0, max: 10.0),
      (label: '₹10L – ₹15L', min: 10.0, max: 15.0),
      (label: '₹15L – ₹25L', min: 15.0, max: 25.0),
      (label: 'Above ₹25L', min: 25.0, max: 9999.0),
    ];
    const bikeBudgets = <({String label, double min, double max})>[
      (label: 'Under ₹80K', min: 0.0, max: 0.8),
      (label: '₹80K – ₹1.2L', min: 0.8, max: 1.2),
      (label: '₹1.2L – ₹2L', min: 1.2, max: 2.0),
      (label: '₹2L – ₹4L', min: 2.0, max: 4.0),
      (label: 'Above ₹4L', min: 4.0, max: 9999.0),
    ];

    final budgets = isCars ? carBudgets : bikeBudgets;
    final bodyStyles = isCars
        ? const ['SUV', 'Hatchback', 'Sedan', 'MUV']
        : const ['Scooter', 'Commuter', 'Sports', 'Cruiser', 'Adventure'];
    final fuels = isCars
        ? const ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid']
        : <String>['Petrol', 'Electric', if (_hasBikeCng) 'CNG'];
    final gearSpecs = isCars
        ? const ['Manual', 'Automatic', '5 Seater', '6-7 Seater']
        : const ['Gearless', 'Geared', '100–125cc', '150cc+'];

    bool hasSelectionForTab(int idx) => switch (idx) {
          0 => _finderCriteria.budgetLabel != null,
          1 => _finderCriteria.bodyStyle != null,
          2 => _finderCriteria.fuel != null,
          _ => _finderCriteria.gearOrSpec != null,
        };

    Widget buildOptionPill({
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF18181B) : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: active ? Colors.white : const Color(0xFF374151),
            ),
          ),
        ),
      );
    }

    List<Widget> buildActiveOptions() {
      switch (_finderTabIndex) {
        case 0:
          return budgets.map((b) {
            final active = _finderCriteria.budgetLabel == b.label;
            return buildOptionPill(
              label: b.label,
              active: active,
              onTap: () {
                setState(() {
                  _finderCriteria = active
                      ? _finderCriteria.copyWith(clearBudget: true)
                      : _finderCriteria.copyWith(
                          budgetLabel: b.label,
                          minBudgetLakh: b.min,
                          maxBudgetLakh: b.max,
                        );
                });
                _refreshFinderCount();
              },
            );
          }).toList();
        case 1:
          return bodyStyles.map((bs) {
            final active = _finderCriteria.bodyStyle == bs;
            return buildOptionPill(
              label: bs,
              active: active,
              onTap: () {
                setState(() {
                  _finderCriteria = active
                      ? _finderCriteria.copyWith(clearBodyStyle: true)
                      : _finderCriteria.copyWith(bodyStyle: bs);
                });
                _refreshFinderCount();
              },
            );
          }).toList();
        case 2:
          return fuels.map((f) {
            final active = _finderCriteria.fuel == f;
            return buildOptionPill(
              label: f,
              active: active,
              onTap: () {
                setState(() {
                  _finderCriteria = active
                      ? _finderCriteria.copyWith(clearFuel: true)
                      : _finderCriteria.copyWith(fuel: f);
                });
                _refreshFinderCount();
              },
            );
          }).toList();
        default:
          return gearSpecs.map((gs) {
            final active = _finderCriteria.gearOrSpec == gs;
            return buildOptionPill(
              label: gs,
              active: active,
              onTap: () {
                setState(() {
                  _finderCriteria = active
                      ? _finderCriteria.copyWith(clearGearOrSpec: true)
                      : _finderCriteria.copyWith(gearOrSpec: gs);
                });
                _refreshFinderCount();
              },
            );
          }).toList();
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isCars ? 'Find Your Desired Car' : 'Find Your Desired Bike',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111827),
                ),
              ),
              if (_finderCriteria.hasAnyFilter)
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _finderCriteria = VehicleFilterCriteria(
                        category: _category,
                      );
                    });
                    _refreshFinderCount();
                  },
                  child: const Text(
                    'Clear',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(tabLabels.length, (idx) {
                      final activeTab = _finderTabIndex == idx;
                      final hasVal = hasSelectionForTab(idx);
                      return Padding(
                        padding: EdgeInsets.only(
                          right: idx == tabLabels.length - 1 ? 0 : 8,
                        ),
                        child: GestureDetector(
                          onTap: () => setState(() => _finderTabIndex = idx),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: activeTab
                                  ? const Color(0xFFF3F4F6)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: activeTab
                                    ? const Color(0xFFD1D5DB)
                                    : const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tabLabels[idx],
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: activeTab
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: activeTab
                                        ? const Color(0xFF111827)
                                        : const Color(0xFF4B5563),
                                  ),
                                ),
                                if (hasVal) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF059669),
                                      shape: BoxShape.circle,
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
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: buildActiveOptions(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => FilteredVehiclesScreen(
                            initialCriteria: _finderCriteria,
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF18181B),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      isCars
                          ? 'View Matching Cars ($_finderMatchCount)'
                          : 'View Matching Bikes ($_finderMatchCount)',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrowseByBrandSection(ThemeData theme) {
    if (_topBrands.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Browse by Brand',
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BrandExplorerScreen(category: _category),
                    ),
                  );
                },
                child: const Text(
                  'View All Brands',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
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
                              ? BorderSide(color: Colors.grey.shade200)
                              : BorderSide.none,
                          bottom: showBottomBorder
                              ? BorderSide(color: Colors.grey.shade200)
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
                              child: CachedNetworkImage(
                                imageUrl: brand.logoUrl,
                                fit: BoxFit.contain,
                                errorWidget: (_, _, _) => Icon(
                                  Icons.directions_car_outlined,
                                  color: Colors.grey.shade400,
                                  size: 24,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              brand.brand,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 11.5,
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
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BrandExplorerScreen(category: _category),
                  ),
                );
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'View All Brands',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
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
      height: showMileage ? 170 : 152,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: models.length,
        itemBuilder: (context, index) {
          final model = models[index];
          return Container(
            width: 148,
            margin: EdgeInsets.only(right: index == models.length - 1 ? 0 : 10),
            child: Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _openDetail(model),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 76,
                        width: double.infinity,
                        child: CachedNetworkImage(
                          imageUrl: model.cardImageUrl,
                          fit: BoxFit.contain,
                          placeholder: (_, _) => const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                          errorWidget: (_, _, _) => Icon(
                            model.vehicleCategory == 'bike'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_rounded,
                            size: 36,
                            color: Colors.grey.shade400,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        model.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        model.formattedPrice,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF0038A8),
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      if (showMileage &&
                          model.bestMileageDisplay != null &&
                          model.bestMileageDisplay!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Icon(
                              Icons.local_gas_station_rounded,
                              size: 13,
                              color: Colors.green.shade700,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                model.bestMileageDisplay!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.green.shade700,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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
          (m) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: SizedBox(
                width: 68,
                height: 46,
                child: CachedNetworkImage(
                  imageUrl: m.cardImageUrl,
                  fit: BoxFit.contain,
                  errorWidget: (_, _, _) => const Icon(Icons.directions_car),
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      m.displayTitle,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (m.isDiscontinued)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        m.discontinuedLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                ],
              ),
              subtitle: Text(
                '${m.formattedPrice}${m.bestMileageDisplay != null ? ' • ${m.bestMileageDisplay}' : ''}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openDetail(m),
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
          color: selected ? const Color(0xFF18181B) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.grey.shade700,
            fontWeight: FontWeight.w700,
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
      height: 32,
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
                color: active ? const Color(0xFF18181B) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: active
                      ? const Color(0xFF18181B)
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
