import 'package:flutter/material.dart';

import '../services/garage_finder_service.dart';

class SosGaragesScreen extends StatefulWidget {
  const SosGaragesScreen({super.key});

  @override
  State<SosGaragesScreen> createState() => SosGaragesScreenState();
}

class SosGaragesScreenState extends State<SosGaragesScreen> {
  GarageSearchResult? _result;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadGarages();
  }

  void refreshIfEmpty() {
    if (!_loading && (_result == null || _result!.garages.isEmpty)) {
      _loadGarages();
    }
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
    final hasError = _result?.hasError ?? false;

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
                        if (hasError || garages.isEmpty) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: _loadGarages,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFE11D48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              backgroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: const Color(0xFFE11D48)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                            child: const Text(
                              'Retry',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (garages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Column(
                        children: [
                          Text(
                            hasError
                                ? 'Could not load verified garages right now.'
                                : 'No nearby garages found right now. Pull to refresh.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade700),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _loadGarages,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  else
                    ...garages.map(
                      (g) => Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          g.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFECFDF5),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.verified_rounded,
                                              size: 12,
                                              color: Color(0xFF059669),
                                            ),
                                            SizedBox(width: 3),
                                            Text(
                                              'Verified',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (g.distanceKm != null) ...[
                                  const SizedBox(width: 8),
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
                                    label: const Text('Directions'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
