import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/used_marketplace_models.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/sell_vehicle_type_dialog.dart';
import 'dealer_portal_screen.dart';
import 'sell_used_vehicle_screen.dart';

class MyUsedListingsScreen extends StatefulWidget {
  const MyUsedListingsScreen({super.key});

  @override
  State<MyUsedListingsScreen> createState() => _MyUsedListingsScreenState();
}

class _MyUsedListingsScreenState extends State<MyUsedListingsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  String? _error;
  List<UsedVehicleListing> _all = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await UsedMarketplaceService.instance.fetchMyListings();
      if (mounted) {
        setState(() {
          _all = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _renew(UsedVehicleListing item) async {
    try {
      await UsedMarketplaceService.instance.renewListing(item.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Extended validity by +30 days!')),
        );
        _load();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _updateStatus(UsedVehicleListing item, String status) async {
    try {
      await UsedMarketplaceService.instance.updateListingStatus(item.id, status);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Listing marked as $status.')),
        );
        _load();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _all.where((l) => l.status == 'active' && (l.daysRemaining ?? 30) > 5).toList();
    final expiring = _all.where((l) => l.status == 'active' && (l.daysRemaining ?? 30) <= 5).toList();
    final expired = _all.where((l) => l.status == 'expired').toList();
    final sold = _all.where((l) => l.status == 'sold').toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Listings', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DealerPortalScreen()),
              );
            },
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.storefront_outlined, size: 18),
            label: const Text('Dealer Portal'),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: 'Active (${active.length})'),
            Tab(text: 'Expiring Soon (${expiring.length})'),
            Tab(text: 'Expired (${expired.length})'),
            Tab(text: 'Sold (${sold.length})'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final posted = await showSellVehicleTypeDialog(context);
          if (posted == true) _load();
        },
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 10),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildList(active),
                    _buildList(expiring),
                    _buildList(expired),
                    _buildList(sold),
                  ],
                ),
    );
  }

  Widget _buildList(List<UsedVehicleListing> items) {
    if (items.isEmpty) {
      return const Center(
        child: Text('No listings in this tab.', style: TextStyle(color: Color(0xFF6B7280))),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final item = items[i];
          final days = item.daysRemaining ?? 0;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: item.photoUrls.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: item.photoUrls.first,
                                width: 76,
                                height: 64,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 76,
                                height: 64,
                                color: const Color(0xFFE5E7EB),
                                child: const Icon(Icons.directions_car, color: Color(0xFF9CA3AF)),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item.mfgYear} ${item.displayTitle}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatUsedRupees(item.askingPrice),
                              style: const TextStyle(
                                color: Color(0xFF0038A8),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (item.status == 'active')
                              Text(
                                '$days days left',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: days <= 5 ? const Color(0xFFD97706) : const Color(0xFF059669),
                                ),
                              )
                            else
                              Text(
                                item.status.toUpperCase(),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6B7280)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (item.status != 'sold') ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          if (item.status == 'active') ...[
                            Flexible(
                              child: SizedBox(
                                height: 36,
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    final updated = await Navigator.of(context).push<bool>(
                                      MaterialPageRoute(
                                        builder: (_) => SellUsedVehicleScreen(existingListing: item),
                                      ),
                                    );
                                    if (updated == true) _load();
                                  },
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.edit_outlined, size: 14),
                                  label: const Text(
                                    'Edit',
                                    style: TextStyle(fontSize: 12),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: SizedBox(
                              height: 36,
                              child: OutlinedButton.icon(
                                onPressed: () => _renew(item),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.refresh_rounded, size: 14),
                                label: const Text(
                                  'Renew +30d',
                                  style: TextStyle(fontSize: 12),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SizedBox(
                              height: 36,
                              child: FilledButton.tonal(
                                onPressed: () => _updateStatus(item, 'sold'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFE0E7FF),
                                  foregroundColor: const Color(0xFF1E3A8A),
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Text(
                                  'Mark Sold',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Delete Listing',
                            child: Material(
                              color: const Color(0xFFFEF2F2),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(color: Color(0xFFFECACA)),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _updateStatus(item, 'deleted'),
                                child: const SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
