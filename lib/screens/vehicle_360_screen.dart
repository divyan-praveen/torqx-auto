import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';

class Vehicle360Screen extends StatefulWidget {
  final CatalogModel model;

  const Vehicle360Screen({super.key, required this.model});

  @override
  State<Vehicle360Screen> createState() => _Vehicle360ScreenState();
}

class _Vehicle360ScreenState extends State<Vehicle360Screen> {
  static const List<String> _orderedCategories = [
    'Overview',
    'Exterior',
    'Infotainment',
    'Dashboard',
    'Seats',
  ];

  static const Map<String, List<String>> _categoryKeywords = {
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
      'head rest',
      'headrest',
      'upholstery',
      'rear space',
      'legroom',
      'armrest',
      'boot',
      'interior',
    ],
    'Exterior': [
      'front',
      'rear',
      'back',
      'side',
      'profile',
      'wheel',
      'alloy',
      'headlamp',
      'headlight',
      'taillight',
      'tail light',
      'mirror',
      'grille',
      'sunroof',
      'rooftop',
      'roof',
      'exterior',
      'bumper',
    ],
  };

  late final List<Map<String, String>> _frames;
  late final List<String> _availableCategories;
  late final Map<String, int> _categoryStartIndex;
  int _frameIndex = 0;
  double _dragAccumulator = 0;
  bool _autoSpin = false;
  Timer? _spinTimer;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _initOrderedFrames(widget.model);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      for (final f in _frames) {
        final url = f['url'] ?? '';
        if (url.isNotEmpty) {
          precacheImage(CachedNetworkImageProvider(url), context);
        }
      }
    }
  }

  @override
  void dispose() {
    _spinTimer?.cancel();
    super.dispose();
  }

  String _classifyLabel(String rawLabel) {
    final lower = rawLabel.toLowerCase();
    for (final cat in const ['Infotainment', 'Dashboard', 'Seats', 'Exterior']) {
      final keywords = _categoryKeywords[cat] ?? const [];
      if (keywords.any(lower.contains)) {
        return cat;
      }
    }
    return 'Overview';
  }

  void _initOrderedFrames(CatalogModel model) {
    final buckets = <String, List<Map<String, String>>>{
      for (final cat in _orderedCategories) cat: [],
    };
    final seenUrls = <String>{};

    for (final g in model.galleryImages) {
      final url = (g['url'] ?? '').toString().trim();
      final label = (g['label'] ?? 'Studio View').toString().trim();
      if (url.isEmpty || seenUrls.contains(url)) continue;
      seenUrls.add(url);
      final category = _classifyLabel(label);
      buckets[category]!.add({
        'url': url,
        'label': label.isEmpty ? category : label,
        'category': category,
      });
    }

    if (model.galleryImages.isEmpty) {
      for (final c in model.colorOptions) {
        final url =
            ((c['image_url'] ?? c['imageUrl'] ?? '').toString()).trim();
        final name = (c['name'] ?? 'Studio View').toString().trim();
        if (url.isEmpty || seenUrls.contains(url)) continue;
        seenUrls.add(url);
        buckets['Overview']!.add({
          'url': url,
          'label': name.isEmpty ? 'Studio View' : name,
          'category': 'Overview',
        });
      }
    }

    final ordered = <Map<String, String>>[];
    final startIdx = <String, int>{};
    final available = <String>[];

    for (final cat in _orderedCategories) {
      final list = buckets[cat]!;
      if (list.isEmpty) continue;
      available.add(cat);
      startIdx[cat] = ordered.length;
      ordered.addAll(list);
    }

    if (ordered.isEmpty) {
      available.add('Overview');
      startIdx['Overview'] = 0;
      ordered.add({
        'url': model.cardImageUrl,
        'label': 'Studio View',
        'category': 'Overview',
      });
    }

    _frames = ordered;
    _availableCategories = available;
    _categoryStartIndex = startIdx;
  }

  void _toggleAutoSpin() {
    if (_frames.length <= 1) return;
    setState(() => _autoSpin = !_autoSpin);
    _spinTimer?.cancel();
    if (_autoSpin) {
      _spinTimer = Timer.periodic(const Duration(milliseconds: 520), (_) {
        if (!mounted) return;
        setState(() {
          _frameIndex = (_frameIndex + 1) % _frames.length;
        });
      });
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (_frames.length <= 1) return;
    if (_autoSpin) _toggleAutoSpin();
    _dragAccumulator += details.delta.dx;
    const stepPixels = 26.0;
    if (_dragAccumulator.abs() >= stepPixels) {
      final steps = (_dragAccumulator / stepPixels).truncate();
      _dragAccumulator -= steps * stepPixels;
      setState(() {
        _frameIndex = (_frameIndex + steps) % _frames.length;
        if (_frameIndex < 0) _frameIndex += _frames.length;
      });
    }
  }

  void _jumpToCategory(String category) {
    final target = _categoryStartIndex[category];
    if (target == null) return;
    if (_autoSpin) {
      _spinTimer?.cancel();
      _autoSpin = false;
    }
    setState(() {
      _frameIndex = target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _frames[_frameIndex];
    final currentUrl = current['url'] ?? widget.model.cardImageUrl;
    final currentLabel = current['label'] ?? 'Studio View';
    final currentCategory = current['category'] ?? 'Overview';

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: Text(
          '${widget.model.displayTitle} 360°',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _toggleAutoSpin,
            icon: Icon(_autoSpin ? Icons.pause_circle_outline : Icons.play_circle_outline),
            tooltip: _autoSpin ? 'Pause Auto-Spin' : 'Auto-Spin',
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: _availableCategories.map((cat) {
                final isSelected = cat == currentCategory;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => _jumpToCategory(cat),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFE6F4F1)
                            : Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF0D9488)
                              : Colors.white.withValues(alpha: 0.22),
                          width: isSelected ? 1.2 : 1.0,
                        ),
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? const Color(0xFF0F766E)
                              : Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              currentLabel,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: CachedNetworkImage(
                    key: ValueKey(currentUrl),
                    imageUrl: currentUrl,
                    fit: BoxFit.contain,
                    fadeInDuration: Duration.zero,
                    placeholder: (_, _) => const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    ),
                    errorWidget: (_, _, _) => const Icon(
                      Icons.directions_car_outlined,
                      color: Colors.white54,
                      size: 64,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.threesixty_rounded, color: Colors.white70, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Drag left or right to rotate 360° (${_frameIndex + 1}/${_frames.length})',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _toggleAutoSpin,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE11D48),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  ),
                  icon: Icon(_autoSpin ? Icons.pause : Icons.play_arrow),
                  label: Text(_autoSpin ? 'Pause Auto-Spin' : 'Auto-Spin 360°'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
