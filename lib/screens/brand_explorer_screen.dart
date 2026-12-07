import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../utils/price_formatter.dart';
import '../widgets/torqx_brand_header.dart';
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
      appBar: TorqXBrandHeader(
        showBackButton: true,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Text(
            'Brands',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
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
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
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
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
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
                                                    const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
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
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: TorqXBrandHeader(
        showBackButton: true,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            '${widget.brand.brand} (${_models.length})',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _models.isEmpty
              ? Center(child: Text('No models found for ${widget.brand.brand}.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _models.length,
                  itemBuilder: (context, index) {
                    final m = _models[index];
                    final vCount = _variantCounts[m.id] ?? 0;
                    final priceRange = PriceFormatter.formatLakhRange(
                      m.startingPriceLakh,
                      m.maxPriceLakh,
                    );

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      color: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: Colors.grey.shade200),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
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
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 112,
                                height: 76,
                                child: CachedNetworkImage(
                                  imageUrl: m.cardImageUrl,
                                  fit: BoxFit.contain,
                                  errorWidget: (_, _, _) => const Icon(
                                    Icons.directions_car_outlined,
                                    size: 40,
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
                                            m.displayTitle,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        if (m.isDiscontinued)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.grey.shade200,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              m.discontinuedLabel,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.grey.shade700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (m.startingPriceLakh > 0 &&
                                        priceRange != 'Price N/A') ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        priceRange,
                                        style: TextStyle(
                                          color: theme.colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 4),
                                    Text(
                                      '${m.fuelTypes.join(', ')} • $vCount ${vCount == 1 ? 'variant' : 'variants'}',
                                      style: TextStyle(
                                        color: Colors.grey.shade600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right),
                            ],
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
