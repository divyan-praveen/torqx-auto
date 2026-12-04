import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../utils/price_formatter.dart';
import 'variant_detail_screen.dart';
import 'vehicle_360_screen.dart';
import 'vehicle_gallery_screen.dart';

class ModelDetailScreen extends StatefulWidget {
  final String slug;
  final CatalogModel? initialModel;

  const ModelDetailScreen({
    super.key,
    required this.slug,
    this.initialModel,
  });

  @override
  State<ModelDetailScreen> createState() => _ModelDetailScreenState();
}

class _ModelDetailScreenState extends State<ModelDetailScreen> {
  CatalogModelDetail? _detail;
  bool _loading = true;

  final PageController _heroPageController = PageController();
  int _heroPageIndex = 0;
  String _selectedGalleryCategory = 'Overview';
  bool _showColourStrip = false;
  int? _selectedColorIndex;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _heroPageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final detail = await CatalogDbService.instance.getModelDetail(widget.slug);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loading = false;
    });

    final m = detail?.model ?? widget.initialModel;
    final missingMedia = m == null ||
        m.galleryImages.isEmpty ||
        m.colorOptions.any(
          (c) => ((c['image_url'] ?? c['imageUrl'] ?? '').toString().trim())
              .isEmpty,
        );
    if (missingMedia) {
      final fresh =
          await CatalogDbService.instance.fetchAndCacheModelDetail(widget.slug);
      if (!mounted || fresh == null) return;
      setState(() {
        _detail = fresh;
      });
    }
  }

  static const List<String> _orderedGalleryCategories = [
    'Overview',
    'Exterior',
    'Infotainment',
    'Dashboard',
    'Seats',
  ];

  static const Map<String, List<String>> _galleryCategoryKeywords = {
    'Exterior': [
      'front',
      'rear',
      'side',
      'profile',
      'wheel',
      'alloy',
      'headlamp',
      'taillight',
      'mirror',
      'grille',
      'sunroof',
      'roof',
      'exterior',
    ],
    'Infotainment': [
      'infotainment',
      'touchscreen',
      'screen',
      'display',
      'audio',
      'speaker',
      'carplay',
      'android auto',
      'console',
    ],
    'Dashboard': [
      'dashboard',
      'cockpit',
      'steering',
      'instrument',
      'cluster',
      'odometer',
      'ac',
      'climate',
      'gear',
      'cabin',
    ],
    'Seats': [
      'seat',
      'upholstery',
      'rear space',
      'legroom',
      'headrest',
      'armrest',
      'boot',
      'interior',
    ],
  };

  Map<String, List<String>> _categorizeGalleryImages(CatalogModel model) {
    final buckets = <String, List<String>>{
      'Overview': [],
      'Exterior': [],
      'Infotainment': [],
      'Dashboard': [],
      'Seats': [],
    };

    for (final item in model.galleryImages) {
      final url = (item['url'] ?? '').toString().trim();
      if (url.isEmpty) continue;
      buckets['Overview']!.add(url);

      final label = (item['label'] ?? '').toString().toLowerCase();
      if (label.isEmpty) continue;

      for (final entry in _galleryCategoryKeywords.entries) {
        if (entry.value.any((kw) => label.contains(kw))) {
          buckets[entry.key]!.add(url);
        }
      }
    }

    if (buckets['Overview']!.isEmpty && model.cardImageUrl.isNotEmpty) {
      buckets['Overview']!.add(model.cardImageUrl);
    }

    return buckets;
  }

  List<String> _availableGalleryCategories(Map<String, List<String>> buckets) {
    final available = <String>['Overview'];
    for (final cat in _orderedGalleryCategories) {
      if (cat == 'Overview') continue;
      if ((buckets[cat]?.isNotEmpty ?? false)) {
        available.add(cat);
      }
    }
    return available;
  }

  List<String> _heroImages(CatalogModel model) {
    final buckets = _categorizeGalleryImages(model);
    final catImages = buckets[_selectedGalleryCategory];
    if (catImages != null && catImages.isNotEmpty) {
      return catImages;
    }
    return buckets['Overview'] ?? [model.cardImageUrl];
  }

  Color _parseHex(String raw) {
    final cleaned = raw.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return Colors.grey.shade400;
  }

  @override
  Widget build(BuildContext context) {
    final model = _detail?.model ?? widget.initialModel;
    final variants = _detail?.variants ?? const <CatalogVariant>[];
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(model?.displayTitle ?? 'Vehicle Details'),
        actions: [
          if (model != null)
            IconButton(
              icon: const Icon(Icons.share_outlined),
              onPressed: () {
                Share.share(
                  '${model.displayTitle} (${model.formattedPrice}) — Explore specs & variants on TorqX Auto!',
                );
              },
            ),
        ],
      ),
      body: model == null && _loading
          ? const Center(child: CircularProgressIndicator())
          : model == null
              ? const Center(child: Text('Vehicle not found in local catalog.'))
              : ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _buildHeroStage(model),
                    _buildGalleryFilterStrip(model),
                    if (_showColourStrip && model.colorOptions.isNotEmpty)
                      _buildColourSwatchStrip(model),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            model.displayTitle,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${PriceFormatter.formatLakhRange(model.startingPriceLakh, model.maxPriceLakh)} (Ex-Showroom)',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (model.isDiscontinued)
                                Chip(
                                  backgroundColor: Colors.grey.shade200,
                                  label: Text(
                                    model.discontinuedLabel,
                                    style: TextStyle(
                                      color: Colors.grey.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (model.bodyType != null &&
                                  model.bodyType!.trim().isNotEmpty &&
                                  model.bodyType!.trim().toUpperCase() != 'N/A')
                                Chip(label: Text(model.bodyType!)),
                              if (model.bestMileageDisplay != null &&
                                  model.bestMileageDisplay!.trim().isNotEmpty &&
                                  model.bestMileageDisplay!.trim().toUpperCase() != 'N/A')
                                Chip(label: Text(model.bestMileageDisplay!)),
                              if (model.engineSummary != null &&
                                  model.engineSummary!.trim().isNotEmpty &&
                                  model.engineSummary!.trim().toUpperCase() != 'N/A')
                                Chip(label: Text(model.engineSummary!)),
                              for (final fuel in model.fuelTypes)
                                if (fuel.trim().isNotEmpty) Chip(label: Text(fuel)),
                            ],
                          ),
                          if (model.quickSummary != null &&
                              model.quickSummary!.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Overview',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              model.quickSummary!,
                              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Text(
                            'Variants (${variants.length})',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (variants.isEmpty)
                            const Text('No variant breakdown available.')
                          else
                            ...variants.map(
                              (v) => Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => VariantDetailScreen(
                                          model: model,
                                          variant: v,
                                        ),
                                      ),
                                    );
                                  },
                                  title: Text(
                                    v.variantName,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  subtitle: Text(
                                    '${v.fuelType} • ${v.transmission}'
                                    '${v.mileageDisplay != null ? ' • ${v.mileageDisplay}' : ''}'
                                    '\nEst. On-Road: ${PriceFormatter.formatLakh(v.estimatedOnRoadLakh)}',
                                  ),
                                  isThreeLine: true,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        PriceFormatter.formatLakh(
                                          v.exShowroomPriceLakh,
                                          shortLakh: true,
                                        ),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.chevron_right,
                                        size: 20,
                                        color: Colors.grey.shade500,
                                      ),
                                    ],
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

  Widget _buildHeroStage(CatalogModel model) {
    final images = _heroImages(model);
    final selectedColor = (_selectedColorIndex != null &&
            _selectedColorIndex! >= 0 &&
            _selectedColorIndex! < model.colorOptions.length)
        ? model.colorOptions[_selectedColorIndex!]
        : null;
    final selectedColorUrl =
        ((selectedColor?['image_url'] ?? selectedColor?['imageUrl'] ?? '')
                .toString())
            .trim();

    return SizedBox(
      width: double.infinity,
      height: 270,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.white),
          if (selectedColorUrl.isNotEmpty)
            GestureDetector(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => VehicleGalleryScreen(
                      model: model,
                      initialTabIndex: 1,
                    ),
                  ),
                );
              },
              child: CachedNetworkImage(
                key: ValueKey(selectedColorUrl),
                imageUrl: selectedColorUrl,
                fit: BoxFit.contain,
                placeholder: (_, _) => const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                errorWidget: (_, _, _) => const Icon(
                  Icons.directions_car_outlined,
                  size: 64,
                  color: Colors.grey,
                ),
              ),
            )
          else
            PageView.builder(
              controller: _heroPageController,
              itemCount: images.length,
              onPageChanged: (idx) => setState(() => _heroPageIndex = idx),
              itemBuilder: (context, idx) {
                return GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => VehicleGalleryScreen(
                          model: model,
                          initialTabIndex: 0,
                        ),
                      ),
                    );
                  },
                  child: CachedNetworkImage(
                    key: ValueKey(images[idx]),
                    imageUrl: images[idx],
                    fit: BoxFit.cover,
                    placeholder: (_, _) => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    errorWidget: (_, _, _) => const Icon(
                      Icons.directions_car_outlined,
                      size: 64,
                      color: Colors.grey,
                    ),
                  ),
                );
              },
            ),
          // Bottom subtle scrim for indicator legibility
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 64,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.28),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Animated pill page indicators centered at bottom
          if (selectedColorUrl.isEmpty && images.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: IgnorePointer(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    images.length > 8 ? 8 : images.length,
                    (idx) {
                      final active = (_heroPageIndex % (images.length > 8 ? 8 : images.length)) == idx;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        height: 6,
                        width: active ? 20 : 6,
                        decoration: BoxDecoration(
                          color: active ? Colors.white : Colors.white.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          // Bottom-left floating 360° and Colour Palette circular buttons
          Positioned(
            left: 14,
            bottom: 14,
            child: Row(
              children: [
                if (model.galleryImages.length > 1 ||
                    model.colorOptions.length > 1)
                  _FloatingHeroButton(
                    tooltip: '360° Exterior View',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Vehicle360Screen(model: model),
                        ),
                      );
                    },
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.threesixty_rounded,
                            size: 20, color: Color(0xFF0F172A)),
                        Text(
                          '360°',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (model.colorOptions.isNotEmpty) ...[
                  if (model.galleryImages.length > 1 ||
                      model.colorOptions.length > 1)
                    const SizedBox(width: 10),
                  _FloatingHeroButton(
                    tooltip: 'Colour Options',
                    active: _showColourStrip,
                    onTap: () {
                      setState(() {
                        _showColourStrip = !_showColourStrip;
                        if (!_showColourStrip) {
                          _selectedColorIndex = null;
                        } else {
                          _selectedColorIndex ??= 0;
                          _selectedGalleryCategory = 'Overview';
                          _heroPageIndex = 0;
                        }
                      });
                    },
                    child: Icon(
                      Icons.palette_outlined,
                      size: 22,
                      color: _showColourStrip
                          ? const Color(0xFFE11D48)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGalleryFilterStrip(CatalogModel model) {
    final buckets = _categorizeGalleryImages(model);
    final categories = _availableGalleryCategories(buckets);
    final activeCategory =
        categories.contains(_selectedGalleryCategory) ? _selectedGalleryCategory : 'Overview';

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: categories.map((cat) {
            final isSelected = cat == activeCategory && _selectedColorIndex == null;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedGalleryCategory = cat;
                    _heroPageIndex = 0;
                    _selectedColorIndex = null;
                    _showColourStrip = false;
                  });
                  if (_heroPageController.hasClients) {
                    _heroPageController.jumpToPage(0);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFFE6F4F1) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF0D9488)
                          : const Color(0xFFE2E8F0),
                      width: isSelected ? 1.2 : 1.0,
                    ),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? const Color(0xFF0F766E)
                          : const Color(0xFF334155),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildColourSwatchStrip(CatalogModel model) {
    final colors = model.colorOptions;
    final activeIdx = (_selectedColorIndex ?? 0).clamp(0, colors.length - 1);
    final activeName = (colors[activeIdx]['name'] ?? 'Colour').toString();

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                activeName,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(() {
                  _showColourStrip = false;
                  _selectedColorIndex = null;
                }),
                child: Text(
                  'Reset to Gallery',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: colors.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, idx) {
                final hex = (colors[idx]['hex'] ?? '').toString();
                final isSelected = idx == activeIdx;
                return GestureDetector(
                  onTap: () => setState(() {
                    _selectedColorIndex = idx;
                    _selectedGalleryCategory = 'Overview';
                    _heroPageIndex = 0;
                  }),
                  child: Container(
                    width: 32,
                    height: 32,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFE11D48)
                            : Colors.grey.shade300,
                        width: isSelected ? 2.2 : 1,
                      ),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _parseHex(hex),
                        shape: BoxShape.circle,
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

class _FloatingHeroButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final String tooltip;
  final bool active;

  const _FloatingHeroButton({
    required this.child,
    required this.onTap,
    required this.tooltip,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: CircleBorder(
          side: active
              ? const BorderSide(color: Color(0xFFE11D48), width: 1.5)
              : BorderSide.none,
        ),
        elevation: 4,
        shadowColor: Colors.black26,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
