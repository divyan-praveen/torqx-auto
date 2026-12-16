import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'model_detail_screen.dart';

class BrandExplorerScreen extends StatefulWidget {
  final String category;

  const BrandExplorerScreen({super.key, this.category = 'car'});

  @override
  State<BrandExplorerScreen> createState() => _BrandExplorerScreenState();
}

class _BrandExplorerScreenState extends State<BrandExplorerScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<CatalogBrand> _allBrands = const [];
  List<CatalogBrand> _filteredBrands = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBrands() async {
    final brands =
        await CatalogDbService.instance.getBrands(category: widget.category);
    if (!mounted) return;
    setState(() {
      _allBrands = brands;
      _filteredBrands = brands;
      _loading = false;
    });
  }

  void _filter(String query) {
    final q = query.trim().toLowerCase();
    setState(() {
      _filteredBrands = q.isEmpty
          ? _allBrands
          : _allBrands
              .where((b) => b.brand.toLowerCase().contains(q))
              .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: const TorqXBrandHeader(
        title: 'Brands',
        showBackButton: true,
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading brands...'),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: TextField(
                    controller: _searchController,
                    onChanged: _filter,
                    decoration: InputDecoration(
                      hintText: 'Search',
                      prefixIcon: const Icon(Icons.search, color: Color(0xFF0038A8)),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                _filter('');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 2, 12, 8),
                  child: Text(
                    'Which is your favourite brand?',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                Expanded(
                  child: _filteredBrands.isEmpty
                      ? const Center(child: Text('No matching brands found.'))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                            childAspectRatio: 0.96,
                          ),
                          itemCount: _filteredBrands.length,
                          itemBuilder: (context, index) {
                            final b = _filteredBrands[index];
                            return Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => BrandModelsScreen(
                                        brand: b,
                                        category: widget.category,
                                      ),
                                    ),
                                  );
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Colors.grey.shade200,
                                    ),
                                  ),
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
                                        child: b.logoUrl.trim().isEmpty
                                            ? _BrandMonogramBadge(name: b.brand)
                                            : CachedNetworkImage(
                                                imageUrl: b.logoUrl,
                                                fit: BoxFit.contain,
                                                placeholder: (_, _) =>
                                                    const Center(
                                                  child: TorqxMuscleCarLoader(
                                                    compact: true,
                                                    height: 28,
                                                  ),
                                                ),
                                                errorWidget: (_, _, _) =>
                                                    _BrandMonogramBadge(
                                                  name: b.brand,
                                                ),
                                              ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        b.brand,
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
              ],
            ),
    );
  }
}

class BrandModelsScreen extends StatefulWidget {
  final CatalogBrand brand;
  final String category;

  const BrandModelsScreen({
    super.key,
    required this.brand,
    required this.category,
  });

  @override
  State<BrandModelsScreen> createState() => _BrandModelsScreenState();
}

class _BrandModelsScreenState extends State<BrandModelsScreen> {
  List<CatalogModel> _models = const [];
  Map<int, int> _variantCounts = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  Future<void> _loadModels() async {
    final models = await CatalogDbService.instance.getModelsByBrand(
      widget.brand.brand,
      category: widget.category,
    );
    final counts = await CatalogDbService.instance
        .getVariantCountsForModels(models.map((m) => m.id).toList());
    if (!mounted) return;
    setState(() {
      _models = models;
      _variantCounts = counts;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: TorqXBrandHeader(
        title: widget.brand.brand,
        showBackButton: true,
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading models...'),
            )
          : _models.isEmpty
              ? Center(child: Text('No models found for ${widget.brand.brand}.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: _models.length,
                  itemBuilder: (context, index) {
                    final m = _models[index];
                    final vCount = _variantCounts[m.id] ?? 0;
                    final priceRange = PriceFormatter.formatLakhRange(
                      m.startingPriceLakh,
                      m.maxPriceLakh,
                    );
                    final cleanFuelSummary = m.fuelTypes.join(', ');
                    final bodyType = (m.bodyType ?? '').trim();
                    final summaryParts = [
                      if (cleanFuelSummary.isNotEmpty) cleanFuelSummary,
                      if (bodyType.isNotEmpty) bodyType,
                      if (m.isDiscontinued) m.discontinuedLabel,
                    ];
                    final summaryText = summaryParts.join(' • ');

                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Material(
                          color: Colors.white,
                          child: InkWell(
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  height: 175,
                                  width: double.infinity,
                                  color: const Color(0xFFF8FAFC),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 12,
                                        ),
                                        child: CachedNetworkImage(
                                          imageUrl: m.cardImageUrl,
                                          fit: BoxFit.contain,
                                          memCacheWidth: 720,
                                          placeholder: (_, _) => const SizedBox.shrink(),
                                          errorWidget: (_, _, _) => const Center(
                                            child: Icon(
                                              Icons.directions_car_outlined,
                                              size: 48,
                                              color: Color(0xFF9CA3AF),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 10,
                                        right: 10,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xB3111827),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '$vCount ${vCount == 1 ? 'variant' : 'variants'}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              m.displayTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF111827),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            priceRange,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0038A8),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              summaryText.isNotEmpty
                                                  ? summaryText
                                                  : m.brand,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Color(0xFF6B7280),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            'View Details ›',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF0038A8),
                                            ),
                                          ),
                                        ],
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
                  },
                ),
    );
  }
}

class _BrandMonogramBadge extends StatelessWidget {
  final String name;
  const _BrandMonogramBadge({required this.name});

  String _initials() {
    final parts = name
        .trim()
        .split(RegExp(r'[\s-]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'TX';
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    final word = parts[0];
    return word.length >= 2
        ? word.substring(0, 2).toUpperCase()
        : word[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Text(
          _initials(),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0038A8),
          ),
        ),
      ),
    );
  }
}
