import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';
import '../utils/price_formatter.dart';

class VariantDetailScreen extends StatefulWidget {
  final CatalogModel model;
  final CatalogVariant variant;

  const VariantDetailScreen({
    super.key,
    required this.model,
    required this.variant,
  });

  @override
  State<VariantDetailScreen> createState() => _VariantDetailScreenState();
}

class _VariantDetailScreenState extends State<VariantDetailScreen> {
  late CatalogVariant _variant;

  @override
  void initState() {
    super.initState();
    _variant = widget.variant;
    _loadVariantById();
  }

  int _countSpecKeys(CatalogVariant v) {
    int count = 0;
    for (final section in v.specifications.values) {
      if (section is Map) {
        count += section.length;
      }
    }
    return count > 0 ? count : v.fullSpecifications.length;
  }

  Future<void> _loadVariantById() async {
    final fresh = await CatalogDbService.instance.getVariantById(widget.variant.id);
    if (!mounted) return;
    if (fresh != null) {
      setState(() {
        _variant = fresh;
      });
    }

    final current = fresh ?? _variant;
    final needsRemote = _countSpecKeys(current) <= 9 ||
        (current.includedFeatures.isEmpty && current.missingFeatures.isEmpty);
    if (needsRemote) {
      final detail = await CatalogDbService.instance
          .fetchAndCacheModelDetail(widget.model.slug);
      if (!mounted || detail == null) return;
      CatalogVariant? matched;
      for (final item in detail.variants) {
        if (item.id == current.id ||
            item.variantName.toLowerCase() ==
                current.variantName.toLowerCase()) {
          matched = item;
          break;
        }
      }
      if (matched != null) {
        setState(() {
          _variant = matched!;
        });
      }
    }
  }

  Map<String, List<String>> _groupFeatures(List<Map<String, String>> items) {
    final grouped = <String, List<String>>{};
    for (final item in items) {
      final cat = item['category'] ?? 'Features';
      final name = item['name'] ?? '';
      final val = (item['value'] ?? '').trim();
      if (name.isEmpty) continue;
      final display = (val.isNotEmpty && val.toLowerCase() != 'yes' && val.toLowerCase() != 'true')
          ? '$name: $val'
          : name;
      grouped.putIfAbsent(cat, () => []).add(display);
    }
    return grouped;
  }

  List<_HighlightItem> _extractVariantHighlights(List<Map<String, String>> included) {
    final rules = <({String label, IconData icon, bool Function(String n, String v) match})>[
      (
        label: 'Sunroof',
        icon: Icons.wb_sunny_outlined,
        match: (n, v) => n.contains('sunroof'),
      ),
      (
        label: 'Touchscreen',
        icon: Icons.touch_app_outlined,
        match: (n, v) =>
            n.contains('touchscreen') ||
            (n.contains('infotainment') && v.contains('touch')) ||
            (n.contains('display') && !n.contains('instrument')),
      ),
      (
        label: 'Cruise Control',
        icon: Icons.speed_outlined,
        match: (n, v) => n.contains('cruise control'),
      ),
      (
        label: 'Alloy Wheels',
        icon: Icons.tire_repair_outlined,
        match: (n, v) =>
            n.contains('alloy') || (n.contains('wheel') && v.contains('alloy')),
      ),
      (
        label: 'Auto Climate',
        icon: Icons.ac_unit_outlined,
        match: (n, v) =>
            n.contains('climate control') ||
            (n.contains('air conditioner') && v.contains('automatic')),
      ),
      (
        label: '360° Camera',
        icon: Icons.cameraswitch_outlined,
        match: (n, v) =>
            (n.contains('parking assist') && v.contains('360')) ||
            v.contains('360 degree'),
      ),
      (
        label: 'Wireless Charger',
        icon: Icons.battery_charging_full_outlined,
        match: (n, v) => n.contains('wireless charger'),
      ),
      (
        label: 'Push Start',
        icon: Icons.power_settings_new_outlined,
        match: (n, v) => n.contains('button start') || n.contains('keyless start'),
      ),
      (
        label: 'LED Headlamps',
        icon: Icons.light_mode_outlined,
        match: (n, v) =>
            (n.contains('headlamp') || n.contains('headlight')) && v.contains('led'),
      ),
    ];

    final found = <_HighlightItem>[];
    for (final rule in rules) {
      final hit = included.any((item) {
        final n = (item['name'] ?? '').toLowerCase();
        final v = (item['value'] ?? '').toLowerCase();
        return rule.match(n, v);
      });
      if (hit) {
        found.add(_HighlightItem(icon: rule.icon, label: rule.label));
      }
      if (found.length >= 6) break;
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final v = _variant;
    final theme = Theme.of(context);
    final included = v.includedFeatures;
    final missing = v.missingFeatures;
    final highlights = _extractVariantHighlights(included);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          widget.model.displayTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v.variantName,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      PriceFormatter.formatLakh(v.exShowroomPriceLakh),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '(Est. On-Road: ${PriceFormatter.formatLakh(v.estimatedOnRoadLakh, shortLakh: true)})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _MetaChip(icon: Icons.local_gas_station, label: v.fuelType),
                    _MetaChip(icon: Icons.settings, label: v.transmission),
                    if (v.mileageDisplay != null && v.mileageDisplay!.isNotEmpty)
                      _MetaChip(icon: Icons.speed, label: v.mileageDisplay!),
                  ],
                ),
                if (highlights.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Variant Highlights',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade600,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: highlights
                          .map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: const Color(0xFFA7F3D0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      h.icon,
                                      size: 13,
                                      color: const Color(0xFF047857),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      h.label,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF065F46),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _buildBodyTabs(v, included, missing),
        ],
      ),
    );
  }

  Widget _buildBodyTabs(
    CatalogVariant v,
    List<Map<String, String>> included,
    List<Map<String, String>> missing,
  ) {
    final hasAnySpecs =
        v.specifications.isNotEmpty || v.fullSpecifications.isNotEmpty;
    final dynamicTabs = <({String title, Widget view})>[
      if (included.isNotEmpty)
        (
          title: 'Included (${included.length})',
          view: _buildFeatureList(included, isIncluded: true),
        ),
      if (missing.isNotEmpty)
        (
          title: 'Not Included (${missing.length})',
          view: _buildFeatureList(missing, isIncluded: false),
        ),
      if (hasAnySpecs)
        (
          title: 'Full Specs',
          view: _buildFullSpecsTab(v),
        ),
    ];

    if (dynamicTabs.isEmpty) {
      return Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline, size: 42, color: Colors.grey.shade400),
                const SizedBox(height: 12),
                Text(
                  'Detailed specifications are not available for this variant',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Expanded(
      child: DefaultTabController(
        length: dynamicTabs.length,
        child: Column(
          children: [
            Container(
              color: Colors.white,
              child: TabBar(
                labelColor: const Color(0xFF0F172A),
                unselectedLabelColor: Colors.grey.shade600,
                indicatorColor: const Color(0xFFE11D48),
                indicatorWeight: 3,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                labelStyle: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 12.5),
                unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.w600, fontSize: 12.5),
                tabs: dynamicTabs
                    .map(
                      (t) => Tab(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(t.title),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: dynamicTabs.map((t) => t.view).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureList(
    List<Map<String, String>> items, {
    required bool isIncluded,
  }) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            isIncluded
                ? 'Feature checklist is not available for this variant yet.'
                : 'No missing features recorded for this variant.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
      );
    }

    final grouped = _groupFeatures(items);
    final categories = grouped.keys.toList();

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: categories.length,
      itemBuilder: (context, idx) {
        final cat = categories[idx];
        final list = grouped[cat]!;
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                ...list.map(
                  (feat) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isIncluded
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 18,
                          color: isIncluded
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFE11D48).withValues(alpha: 0.78),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            feat,
                            style: TextStyle(
                              fontSize: 13,
                              color: isIncluded
                                  ? const Color(0xFF1E293B)
                                  : Colors.grey.shade700,
                              fontWeight:
                                  isIncluded ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullSpecsTab(CatalogVariant v) {
    final specs = <String, Map<String, dynamic>>{};
    for (final entry in v.specifications.entries) {
      if (entry.value is Map) {
        specs[entry.key] = Map<String, dynamic>.from(entry.value as Map);
      }
    }
    if (specs.isEmpty && v.fullSpecifications.isNotEmpty) {
      specs['Key Specifications'] = v.fullSpecifications;
    }

    if (specs.isEmpty) {
      return const Center(child: Text('No detailed specifications available.'));
    }

    final categories = specs.keys.toList();
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: categories.length,
      itemBuilder: (context, idx) {
        final cat = categories[idx];
        final rows = specs[cat]!.entries.toList();
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF0038A8),
                  ),
                ),
                const SizedBox(height: 8),
                ...rows.map(
                  (e) => Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Colors.grey.shade100),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(
                            e.key,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 6,
                          child: Text(
                            e.value.toString(),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HighlightItem {
  final IconData icon;
  final String label;

  const _HighlightItem({required this.icon, required this.label});
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF0038A8)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
