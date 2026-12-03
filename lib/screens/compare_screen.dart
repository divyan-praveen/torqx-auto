import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/catalog_models.dart';
import '../services/catalog_db_service.dart';

class CompareScreen extends StatefulWidget {
  final String category;

  const CompareScreen({super.key, this.category = 'car'});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final List<CatalogModel> _selected = [];
  bool _loadingInitial = true;

  @override
  void initState() {
    super.initState();
    _loadDefaultComparison();
  }

  @override
  void didUpdateWidget(covariant CompareScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      setState(() => _loadingInitial = true);
      _loadDefaultComparison();
    }
  }

  Future<void> _loadDefaultComparison() async {
    final popular = await CatalogDbService.instance.searchModels(
      category: widget.category,
      limit: 2,
    );
    if (!mounted) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(popular);
      _loadingInitial = false;
    });
  }

  Future<void> _pickVehicle(int slotIndex) async {
    final targetCategory = (_selected.isNotEmpty && slotIndex > 0)
        ? _selected[0].vehicleCategory
        : widget.category;
    final controller = TextEditingController();
    List<CatalogModel> results = await CatalogDbService.instance.searchModels(
      category: targetCategory,
      limit: 25,
    );

    if (!mounted) return;
    final picked = await showModalBottomSheet<CatalogModel>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search model to compare...',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (q) async {
                        final list = await CatalogDbService.instance
                            .searchModels(
                          query: q,
                          category: targetCategory,
                          limit: 25,
                        );
                        setModalState(() => results = list);
                      },
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, idx) {
                        final m = results[idx];
                        return ListTile(
                          leading: SizedBox(
                            width: 56,
                            height: 40,
                            child: CachedNetworkImage(
                              imageUrl: m.cardImageUrl,
                              fit: BoxFit.contain,
                              errorWidget: (_, _, _) =>
                                  const Icon(Icons.directions_car),
                            ),
                          ),
                          title: Text(m.displayTitle),
                          subtitle: Text(m.formattedPrice),
                          onTap: () => Navigator.of(ctx).pop(m),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        if (slotIndex < _selected.length) {
          _selected[slotIndex] = picked;
        } else {
          _selected.add(picked);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Compare Vehicles')),
      body: _loadingInitial
          ? const Center(child: CircularProgressIndicator())
          : _selected.isEmpty
              ? const Center(child: Text('No vehicles available to compare.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: List.generate(2, (idx) {
                        final model = idx < _selected.length ? _selected[idx] : null;
                        return Expanded(
                          child: Card(
                            margin: EdgeInsets.only(
                              right: idx == 0 ? 6 : 0,
                              left: idx == 1 ? 6 : 0,
                            ),
                            child: InkWell(
                              onTap: () => _pickVehicle(idx),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: model == null
                                    ? const Column(
                                        children: [
                                          Icon(Icons.add_circle_outline, size: 32),
                                          SizedBox(height: 6),
                                          Text('Add Vehicle'),
                                        ],
                                      )
                                    : Column(
                                        children: [
                                          SizedBox(
                                            height: 75,
                                            child: CachedNetworkImage(
                                              imageUrl: model.cardImageUrl,
                                              fit: BoxFit.contain,
                                              errorWidget: (_, _, _) =>
                                                  const Icon(Icons.directions_car),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            model.displayTitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Tap to change',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: theme.colorScheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (_selected.length >= 2) ...[
                      _CompareRow(
                        label: 'Starting Price',
                        left: _selected[0].formattedPrice,
                        right: _selected[1].formattedPrice,
                      ),
                      _CompareRow(
                        label: 'Body Type',
                        left: _selected[0].bodyType ?? '-',
                        right: _selected[1].bodyType ?? '-',
                      ),
                      _CompareRow(
                        label: 'Fuel Types',
                        left: _selected[0].fuelTypes.join(', '),
                        right: _selected[1].fuelTypes.join(', '),
                      ),
                      _CompareRow(
                        label: 'Best Mileage',
                        left: _selected[0].bestMileageDisplay ?? '-',
                        right: _selected[1].bestMileageDisplay ?? '-',
                      ),
                      _CompareRow(
                        label: 'Engine',
                        left: _selected[0].engineSummary ?? '-',
                        right: _selected[1].engineSummary ?? '-',
                      ),
                      _CompareRow(
                        label: 'Seating',
                        left: '${_selected[0].seatingCapacity} Seater',
                        right: '${_selected[1].seatingCapacity} Seater',
                      ),
                    ],
                  ],
                ),
    );
  }
}

class _CompareRow extends StatelessWidget {
  final String label;
  final String left;
  final String right;

  const _CompareRow({
    required this.label,
    required this.left,
    required this.right,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              left,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              right,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
