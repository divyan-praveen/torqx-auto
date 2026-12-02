import 'package:flutter/material.dart';

import '../models/catalog_models.dart';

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

class _VariantDetailScreenState extends State<VariantDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Map<String, List<String>> _groupFeatures(List<Map<String, String>> items) {
    final grouped = <String, List<String>>{};
    for (final item in items) {
      final cat = item['category'] ?? 'Features';
      final name = item['name'] ?? '';
      if (name.isEmpty) continue;
      grouped.putIfAbsent(cat, () => []).add(name);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.variant;
    final theme = Theme.of(context);
    final included = v.includedFeatures;
    final missing = v.missingFeatures;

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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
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
                      'Rs. ${v.exShowroomPriceLakh.toStringAsFixed(2)} Lakh',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '(Est. On-Road: Rs. ${v.estimatedOnRoadLakh.toStringAsFixed(2)} L)',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w600,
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
              ],
            ),
          ),
          Container(
            color: Colors.white,
            child: TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF0F172A),
              unselectedLabelColor: Colors.grey.shade600,
              indicatorColor: const Color(0xFFE11D48),
              indicatorWeight: 3,
              labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              tabs: [
                Tab(text: 'Included (${included.length})'),
                Tab(text: 'Not Included (${missing.length})'),
                const Tab(text: 'Full Specs'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildFeatureList(included, isIncluded: true),
                _buildFeatureList(missing, isIncluded: false),
                _buildFullSpecsTab(v),
              ],
            ),
          ),
        ],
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
