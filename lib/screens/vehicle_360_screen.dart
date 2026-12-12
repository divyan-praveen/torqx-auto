import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../widgets/torqx_brand_header.dart';
import '../widgets/torqx_muscle_car_loader.dart';

class Vehicle360Screen extends StatefulWidget {
  final CatalogModel model;

  const Vehicle360Screen({super.key, required this.model});

  @override
  State<Vehicle360Screen> createState() => _Vehicle360ScreenState();
}

class _Vehicle360ScreenState extends State<Vehicle360Screen> {
  late final List<Map<String, String>> _frames;
  int _frameIndex = 0;
  double _dragAccumulator = 0;
  bool _autoSpin = false;
  Timer? _spinTimer;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _frames = _collectExteriorFrames(widget.model);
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

  List<Map<String, String>> _collectExteriorFrames(CatalogModel model) {
    final interiorKeywords = [
      'interior',
      'infotainment',
      'seat',
      'ac ',
      'steering',
      'dashboard',
      'sunroof',
      'boot',
      'cockpit',
      'instrument',
      'cluster',
      'touchscreen',
      'cabin',
    ];

    final seenUrls = <String>{};
    final frames = <Map<String, String>>[];

    for (final g in model.galleryImages) {
      final url = (g['url'] ?? '').toString().trim();
      final label = (g['label'] ?? 'Exterior View').toString().trim();
      if (url.isEmpty || seenUrls.contains(url)) continue;
      final lblLower = label.toLowerCase();
      if (interiorKeywords.any(lblLower.contains)) continue;
      seenUrls.add(url);
      frames.add({'url': url, 'label': label.isEmpty ? 'Exterior View' : label});
    }

    if (frames.length < 3) {
      for (final c in model.colorOptions) {
        final url = (c['image_url'] ?? '').toString().trim();
        final name = (c['name'] ?? 'Studio View').toString().trim();
        if (url.isEmpty || seenUrls.contains(url)) continue;
        seenUrls.add(url);
        frames.add({
          'url': url,
          'label': name.isEmpty ? 'Studio View' : name,
        });
      }
    }

    if (frames.isEmpty) {
      for (final g in model.galleryImages) {
        final url = (g['url'] ?? '').toString().trim();
        if (url.isEmpty || seenUrls.contains(url)) continue;
        seenUrls.add(url);
        frames.add({
          'url': url,
          'label': (g['label'] ?? 'Gallery View').toString(),
        });
      }
    }

    if (frames.isNotEmpty) return frames;
    return [
      {'url': model.cardImageUrl, 'label': 'Studio View'},
    ];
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

  @override
  Widget build(BuildContext context) {
    final current = _frames[_frameIndex];
    final currentUrl = current['url'] ?? widget.model.cardImageUrl;
    final currentLabel = current['label'] ?? 'Exterior View';

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: TorqXBrandHeader(
        title: '${widget.model.displayTitle} 360°',
        showBackButton: true,
        trailing: IconButton(
          onPressed: _toggleAutoSpin,
          icon: Icon(
            _autoSpin ? Icons.pause_circle_outline : Icons.play_circle_outline,
            color: Colors.white,
          ),
          tooltip: _autoSpin ? 'Pause Auto-Spin' : 'Auto-Spin',
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 12),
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
                    imageUrl: currentUrl,
                    fit: BoxFit.contain,
                    fadeInDuration: Duration.zero,
                    placeholder: (_, _) => const Center(
                      child: TorqxMuscleCarLoader(
                        message: 'Loading 360° view...',
                        textColor: Colors.white,
                      ),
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
