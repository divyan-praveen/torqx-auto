import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../widgets/torqx_brand_header.dart';

class VehicleGalleryScreen extends StatefulWidget {
  final CatalogModel model;
  final int initialTabIndex;

  const VehicleGalleryScreen({
    super.key,
    required this.model,
    this.initialTabIndex = 0,
  });

  @override
  State<VehicleGalleryScreen> createState() => _VehicleGalleryScreenState();
}

class _VehicleGalleryScreenState extends State<VehicleGalleryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _selectedColorIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openFullScreenZoom(String imageUrl, String label) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: const TorqXBrandHeader(showBackButton: true),
          body: Center(
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.5,
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.contain,
                placeholder: (_, _) => const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
                errorWidget: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 48,
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
            'Gallery',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Material(
            color: Colors.white,
            child: TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF0F172A),
              unselectedLabelColor: Colors.grey.shade600,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
              indicatorColor: const Color(0xFFE11D48),
              indicatorWeight: 3,
              tabs: const [
                Tab(text: 'IMAGES'),
                Tab(text: 'COLOURS'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildImagesTab(),
                _buildColoursTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagesTab() {
    var images = widget.model.galleryImages;
    if (images.isEmpty && widget.model.colorOptions.isNotEmpty) {
      final seen = <String>{};
      final fallback = <Map<String, dynamic>>[];
      for (final c in widget.model.colorOptions) {
        final url =
            ((c['image_url'] ?? c['imageUrl'] ?? '').toString()).trim();
        if (url.isEmpty || seen.contains(url)) continue;
        seen.add(url);
        fallback.add({
          'url': url,
          'label': (c['name'] ?? 'Studio View').toString(),
        });
      }
      images = fallback;
    }

    if (images.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CachedNetworkImage(
                imageUrl: widget.model.cardImageUrl,
                height: 200,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 12),
              const Text('No additional gallery angles available yet.'),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: images.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = images[index];
        final url = (item['url'] ?? '').toString();
        final label = (item['label'] ?? 'Exterior View').toString();

        return GestureDetector(
          onTap: () => _openFullScreenZoom(url, label),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              height: 230,
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    errorWidget: (_, _, _) => const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 40,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.72),
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    bottom: 12,
                    right: 48,
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const Positioned(
                    right: 12,
                    bottom: 10,
                    child: Icon(
                      Icons.zoom_in_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildColoursTab() {
    final colors = widget.model.colorOptions;
    if (colors.isEmpty) {
      return const Center(child: Text('No colour variants available.'));
    }

    final safeIdx = _selectedColorIndex.clamp(0, colors.length - 1);
    final selected = colors[safeIdx];
    final colorName = (selected['name'] ?? 'Standard').toString();
    final imageUrl =
        ((selected['image_url'] ?? selected['imageUrl'] ?? '').toString())
            .trim();
    final activeImage = imageUrl.isNotEmpty ? imageUrl : widget.model.cardImageUrl;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            height: 260,
            color: Colors.white,
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.0,
              child: CachedNetworkImage(
                key: ValueKey(activeImage),
                imageUrl: activeImage,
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
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ColorDot(hex: (selected['hex'] ?? '').toString(), size: 16),
                const SizedBox(width: 8),
                Text(
                  colorName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 14,
            children: List.generate(colors.length, (idx) {
              final hex = (colors[idx]['hex'] ?? '').toString();
              final isSelected = idx == safeIdx;
              return GestureDetector(
                onTap: () => setState(() => _selectedColorIndex = idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 36,
                  height: 36,
                  padding: EdgeInsets.all(isSelected ? 3 : 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFE11D48)
                          : Colors.grey.shade300,
                      width: isSelected ? 2.5 : 1,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: const Color(0xFFE11D48).withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: _ColorDot(
                    hex: hex,
                    size: isSelected ? 25 : 34,
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _ColorDot extends StatelessWidget {
  final String hex;
  final double size;

  const _ColorDot({required this.hex, this.size = 16});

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
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _parseHex(hex),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black26, width: 1),
      ),
    );
  }
}
