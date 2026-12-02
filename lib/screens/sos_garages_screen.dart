import 'package:flutter/material.dart';

import '../services/garage_finder_service.dart';

class SosGaragesScreen extends StatefulWidget {
  const SosGaragesScreen({super.key});

  @override
  State<SosGaragesScreen> createState() => _SosGaragesScreenState();
}

class _SosGaragesScreenState extends State<SosGaragesScreen> {
  GarageSearchResult? _result;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadGarages();
  }

  Future<void> _loadGarages() async {
    setState(() => _loading = true);
    final res = await GarageFinderService.instance.findNearbyGarages();
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final garages = _result?.garages ?? const <NearbyGarage>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('SOS Breakdown Garages'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadGarages,
            icon: const Icon(Icons.my_location),
            tooltip: 'Refresh GPS',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadGarages,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE11D48).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFE11D48).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.sos_rounded,
                          color: Color(0xFFE11D48),
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _result?.locationNote ??
                                'Verified TorqX Garages ready for breakdown assistance.',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (garages.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          'No nearby garages found right now. Pull to refresh.',
                        ),
                      ),
                    )
                  else
                    ...garages.map(
                      (g) => Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      g.name,
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (g.distanceKm != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${g.distanceKm!.toStringAsFixed(1)} km',
                                        style: TextStyle(
                                          color: theme.colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                g.address,
                                style: TextStyle(
                                  color: Colors.grey.shade700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                g.vehicleCategories,
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: g.phone.isEmpty
                                          ? null
                                          : () => GarageFinderService.instance
                                              .callGarage(g.phone),
                                      icon: const Icon(Icons.call, size: 18),
                                      label: const Text('Call'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () => GarageFinderService
                                          .instance
                                          .navigateToGarage(g),
                                      icon: const Icon(
                                        Icons.directions,
                                        size: 18,
                                      ),
                                      label: const Text('Navigate'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
