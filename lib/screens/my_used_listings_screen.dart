import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/used_marketplace_models.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/sell_vehicle_type_dialog.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'dealer_portal_screen.dart';
import 'sell_used_vehicle_screen.dart';
import 'used_vehicle_detail_screen.dart';

class MyUsedListingsScreen extends StatefulWidget {
  const MyUsedListingsScreen({super.key});

  @override
  State<MyUsedListingsScreen> createState() => _MyUsedListingsScreenState();
}

class _MyUsedListingsScreenState extends State<MyUsedListingsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  bool _hasCachedData = false;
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

  Future<void> _load({bool forceRefresh = false}) async {
    if (!_hasCachedData) {
      final cached = await UsedMarketplaceService.instance
          .getCachedMyListingsFromDisk();
      if (cached != null && mounted) {
        setState(() {
          _all = cached;
          _loading = false;
          _hasCachedData = true;
          _error = null;
        });
      } else if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
        });
      }
    }
    try {
      final items = await UsedMarketplaceService.instance.fetchMyListings(
        forceRefresh: forceRefresh,
      );
      if (mounted) {
        setState(() {
          _all = items;
          _loading = false;
          _hasCachedData = true;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (_hasCachedData) {
            _loading = false;
          } else {
            _error = e.toString().replaceFirst('Exception: ', '');
            _loading = false;
          }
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

  Future<void> _updateStatus(
    UsedVehicleListing item,
    String status, {
    String? soldVia,
  }) async {
    try {
      await UsedMarketplaceService.instance.updateListingStatus(
        item.id,
        status,
        soldVia: soldVia,
      );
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

  Future<void> _confirmRenew(UsedVehicleListing item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Renew Listing?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Extend "${item.displayTitle}" for 30 more days free? Your photos and buyer chats will stay active.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0038A8),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Yes, Renew'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      await _renew(item);
    }
  }

  Future<void> _confirmMarkSold(UsedVehicleListing item) async {
    final soldVia = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mark Vehicle as Sold?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Congratulations! How was "${item.displayTitle}" sold?\n\nNote: Marking as sold will remove the listing and delete its photos from our servers.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop('torqx_auto'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0038A8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Sold via TorqX Auto'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop('other'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0038A8),
                    side: const BorderSide(color: Color(0xFF0038A8)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Sold on Another Platform'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: Color(0xFF6B7280)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (soldVia != null) {
      await _updateStatus(item, 'sold', soldVia: soldVia);
    }
  }

  Future<void> _confirmDelete(UsedVehicleListing item) async {
    final choice = await showDialog<({String status, String? soldVia})>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Delete Listing?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Was "${item.displayTitle}" sold, or do you just want to remove it? All listing photos will be permanently deleted.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton.tonal(
                  onPressed: () =>
                      Navigator.of(ctx).pop((status: 'sold', soldVia: 'torqx_auto')),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEFF6FF),
                    foregroundColor: const Color(0xFF0038A8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Yes, Sold on TorqX Auto',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop((status: 'sold', soldVia: 'other')),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Yes, Sold Elsewhere'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop((status: 'deleted', soldVia: null)),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('No, Delete Permanently'),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: Color(0xFF6B7280)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) {
      await _updateStatus(item, choice.status, soldVia: choice.soldVia);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _all.where((l) => l.status == 'active' && (l.daysRemaining ?? 30) > 5).toList();
    final expiring = _all.where((l) => l.status == 'active' && (l.daysRemaining ?? 30) <= 5).toList();
    final expired = _all.where((l) => l.status == 'expired').toList();
    final sold = _all.where((l) => l.status == 'sold').toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Post Vehicle',
        onPressed: () async {
          final posted = await showSellVehicleTypeDialog(context);
          if (posted == true) _load(forceRefresh: true);
        },
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        child: const Icon(Icons.add_rounded),
      ),
      appBar: AppBar(
        title: const Text('My Listings', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DealerPortalScreen()),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.storefront_outlined, size: 15, color: Colors.white),
                    SizedBox(width: 5),
                    Text(
                      'Dealer',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: false,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          indicatorColor: Colors.white,
          indicatorWeight: 2.5,
          dividerColor: Colors.white24,
          tabs: [
            Tab(
              child: Text(
                'Active (${active.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tab(
              child: Text(
                'Expiring (${expiring.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tab(
              child: Text(
                'Expired (${expired.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tab(
              child: Text(
                'Sold (${sold.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading your listings...'),
            )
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
      onRefresh: () => _load(forceRefresh: true),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final item = items[i];
          final days = item.daysRemaining ?? 30;
          final showExpiryReminder = item.status == 'active' && days <= 2;
          final showRenew = showExpiryReminder || item.status == 'expired';
          final baseName = '${item.mfgYear} ${item.brand} ${item.modelName}';
          final variant = (item.variantName ?? '').trim();
          final titleText = (variant.isNotEmpty &&
                  !item.modelName.toLowerCase().contains(variant.toLowerCase()))
              ? '$baseName $variant'
              : baseName;
          final specsText =
              '${formatKmDriven(item.kmDriven)} • ${item.fuelType} • ${item.transmission}';
          final locText = (item.locality ?? '').trim().isNotEmpty
              ? item.locality!.split(',').first.trim()
              : item.city;
          final badgeText = showExpiryReminder
              ? (days <= 0 ? 'Expires today' : '${days}d left')
              : (item.status != 'active'
                  ? item.status.toUpperCase()
                  : locText);

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: item.photoUrls.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: item.photoUrls.first,
                              width: 96,
                              height: 74,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              width: 96,
                              height: 74,
                              color: const Color(0xFFE5E7EB),
                              child: const Icon(
                                Icons.directions_car,
                                color: Color(0xFF9CA3AF),
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            titleText,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                              color: Color(0xFF111827),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            specsText,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF6B7280),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                formatUsedRupees(item.askingPrice),
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF0038A8),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (badgeText.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: showExpiryReminder
                                          ? const Color(0xFFFEF3C7)
                                          : const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      badgeText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: showExpiryReminder
                                            ? const Color(0xFFB45309)
                                            : const Color(0xFF4B5563),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        color: Color(0xFF6B7280),
                        size: 20,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      onSelected: (value) async {
                        if (value == 'edit') {
                          final updated = await Navigator.of(context).push<bool>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  SellUsedVehicleScreen(existingListing: item),
                            ),
                          );
                          if (updated == true) _load(forceRefresh: true);
                        } else if (value == 'view') {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => UsedVehicleDetailScreen(
                                listingId: item.id,
                                initialListing: item,
                              ),
                            ),
                          );
                        } else if (value == 'delete') {
                          _confirmDelete(item);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit Listing'),
                        ),
                        PopupMenuItem(
                          value: 'view',
                          child: Text('View Listing'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            'Delete',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (item.status != 'sold') ...[
                  const SizedBox(height: 10),
                  const Divider(height: 1, color: Color(0xFFF3F4F6)),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        if (item.status == 'active')
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () async {
                              final updated =
                                  await Navigator.of(context).push<bool>(
                                MaterialPageRoute(
                                  builder: (_) => SellUsedVehicleScreen(
                                    existingListing: item,
                                  ),
                                ),
                              );
                              if (updated == true) _load(forceRefresh: true);
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                    color: Color(0xFF374151),
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'Edit',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF374151),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (showRenew) ...[
                          const SizedBox(width: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _confirmRenew(item),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.refresh_rounded,
                                    size: 16,
                                    color: Color(0xFF0038A8),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Renew',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0038A8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Material(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _confirmMarkSold(item),
                            child: Container(
                              height: 34,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              alignment: Alignment.center,
                              child: const Text(
                                'Mark Sold',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0038A8),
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
          );
        },
      ),
    );
  }
}
