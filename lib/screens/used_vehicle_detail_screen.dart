import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/catalog_db_service.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'dealer_portal_screen.dart';
import 'used_chat_thread_screen.dart';

class UsedVehicleDetailScreen extends StatefulWidget {
  final int listingId;
  final UsedVehicleListing? initialListing;

  const UsedVehicleDetailScreen({
    super.key,
    required this.listingId,
    this.initialListing,
  });

  @override
  State<UsedVehicleDetailScreen> createState() => _UsedVehicleDetailScreenState();
}

class _UsedVehicleDetailScreenState extends State<UsedVehicleDetailScreen> {
  bool _loading = true;
  String? _error;
  UsedVehicleListing? _listing;
  String? _brandLogoUrl;
  PageController? _carouselController;
  int _photoIndex = 0;
  bool _phoneRevealed = false;
  bool _actionBusy = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialListing;
    if (initial != null) {
      _listing = initial;
      _loading = false;
      final totalSlides = initial.photoUrls.isNotEmpty ? initial.photoUrls.length + 1 : 0;
      if (totalSlides > 1) {
        _carouselController = PageController(initialPage: totalSlides * 1000);
      }
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _carouselController?.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final cached = await UsedMarketplaceService.instance
        .getCachedListingDetailFromDisk(widget.listingId);
    if (cached != null && mounted) {
      final totalSlides = cached.photoUrls.isNotEmpty ? cached.photoUrls.length + 1 : 0;
      if (totalSlides > 1 && _carouselController == null) {
        _carouselController = PageController(initialPage: totalSlides * 1000);
      }
      setState(() {
        _listing = cached;
        _loading = false;
        _error = null;
      });
    } else if ((!silent || _listing == null) && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final item = await UsedMarketplaceService.instance.fetchListingDetail(widget.listingId);
      String? logoUrl;
      try {
        logoUrl = await CatalogDbService.instance.getBrandLogoUrl(
          item.brand,
          item.vehicleCategory,
        );
      } catch (_) {}
      if (mounted) {
        final totalSlides = item.photoUrls.isNotEmpty ? item.photoUrls.length + 1 : 0;
        if (totalSlides > 1 && _carouselController == null) {
          _carouselController = PageController(initialPage: totalSlides * 1000);
        }
        setState(() {
          _listing = item;
          _brandLogoUrl = logoUrl;
          if (!silent) _photoIndex = 0;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (_listing == null) {
            _error = e.toString().replaceFirst('Exception: ', '');
          }
          _loading = false;
        });
      }
    }
  }

  void _openFullscreenGallery(List<String> photos, int initialIndex) {
    final item = _listing;
    if (item == null || photos.isEmpty) return;
    final title = '${item.mfgYear} ${item.brand} ${item.modelName}'.trim();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => _UsedVehicleFullScreenGallery(
          listing: item,
          photoUrls: photos,
          initialIndex: initialIndex,
          vehicleTitle: title,
        ),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _callBranch() async {
    final listing = _listing;
    if (listing == null) return;
    if (!listing.showBranchPhone) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This branch has hidden direct phone calls.')),
      );
      return;
    }
    final cleanPhone = listing.dialableBranchPhone;
    if (cleanPhone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Branch phone number is not available.')),
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open dialer for $cleanPhone')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to place call: $cleanPhone')),
        );
      }
    }
  }

  Future<void> _startChat({String? offerText}) async {
    if (_listing == null) return;
    if (!await AuthService.instance.ensureSignedIn(context)) return;
    setState(() => _actionBusy = true);
    try {
      final chatId = await UsedMarketplaceService.instance.startChat(_listing!.id);
      if (offerText != null && offerText.isNotEmpty) {
        await UsedMarketplaceService.instance.sendChatMessage(
          chatId,
          content: offerText,
          messageType: 'offer',
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => UsedChatThreadScreen(
            chatId: chatId,
            title: '${_listing!.mfgYear} ${_listing!.displayTitle}',
            isSeller: false,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _showOfferDialog() async {
    if (_listing == null) return;
    if (!await AuthService.instance.ensureSignedIn(context)) return;
    if (!mounted) return;

    final ctrl = TextEditingController(
      text: ((_listing!.askingPrice * 0.92).round()).toString(),
    );
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make an Offer'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Offer Price (₹)',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Send Offer'),
          ),
        ],
      ),
    );
    if (submitted != null && submitted.isNotEmpty) {
      final amount = int.tryParse(submitted.replaceAll(RegExp(r'[^0-9]'), ''));
      final formatted = amount != null ? formatUsedRupees(amount) : '₹$submitted';
      await _startChat(offerText: 'I would like to offer $formatted');
    }
  }

  Future<void> _callPhone(String phone) async {
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  String _ownerLabel(int n) {
    if (n == 1) return '1st Owner';
    if (n == 2) return '2nd Owner';
    if (n == 3) return '3rd Owner';
    return '${n}th Owner';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: TorqxMuscleCarLoader(message: 'Loading vehicle details...'),
        ),
      );
    }
    if (_error != null || _listing == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error ?? 'Listing not found'),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final item = _listing!;
    final photos = item.photoUrls;
    final totalSlides = photos.isNotEmpty ? photos.length + 1 : 0;
    final isSummarySlide = photos.isNotEmpty && _photoIndex == photos.length;
    final formattedPrice = formatUsedRupees(item.askingPrice);
    final formattedKm = formatKmDriven(item.kmDriven);
    final locationText = item.locality != null && item.locality!.isNotEmpty
        ? '${item.locality}, ${item.city}'
        : item.city;

    final secondarySpecItems = <Widget>[
      _SpecCell(
        icon: Icons.settings_outlined,
        label: 'Transmission',
        value: item.transmission,
      ),
      _SpecCell(
        icon: Icons.person_outline_rounded,
        label: 'Ownership',
        value: _ownerLabel(item.ownerNumber),
      ),
      _SpecCell(
        icon: Icons.badge_outlined,
        label: 'RTO',
        value: item.maskedPlate ?? item.registrationRto ?? 'N/A',
      ),
      if (item.color != null && item.color!.trim().isNotEmpty)
        _SpecCell(
          icon: Icons.palette_outlined,
          label: 'Color',
          value: item.color!.trim(),
        ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          'Used ${item.brand} ${item.modelName}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Share',
            onPressed: () {
              Share.share(
                'Check out this ${item.mfgYear} ${item.displayTitle} for $formattedPrice in $locationText on TorqX Auto!',
              );
            },
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: item.dealerId != null
              ? Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _callBranch,
                        icon: const Icon(Icons.call_outlined, size: 18),
                        label: const Text(
                          'Call Branch',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0038A8),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF0038A8), width: 1.3),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => DealerStorefrontScreen(dealerId: item.dealerId!),
                            ),
                          );
                        },
                        icon: const Icon(Icons.storefront_outlined, size: 18),
                        label: const Text(
                          'View All Vehicles',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0038A8),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _actionBusy ? null : _showOfferDialog,
                        icon: const Icon(Icons.local_offer_outlined, size: 18),
                        label: const Text('Make an Offer'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0038A8),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF0038A8), width: 1.2),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _actionBusy ? null : () => _startChat(),
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                        label: const Text('Chat with Seller'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0038A8),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          // Top Pill Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_brandLogoUrl != null && _brandLogoUrl!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: CachedNetworkImage(
                          imageUrl: _brandLogoUrl!,
                          width: 16,
                          height: 16,
                          fit: BoxFit.contain,
                          errorWidget: (_, _, _) => Icon(
                            item.vehicleCategory == 'bike'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_filled_rounded,
                            size: 15,
                            color: const Color(0xFF111827),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Icon(
                          item.vehicleCategory == 'bike'
                              ? Icons.two_wheeler_rounded
                              : Icons.directions_car_filled_rounded,
                          size: 15,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    Text(
                      item.brand,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF374151),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  formattedPrice,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0038A8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            locationText,
            style: const TextStyle(
              fontSize: 13.5,
              color: Color(0xFF4B5563),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // Main White 24px Vehicle Showcase Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    height: 220,
                    width: double.infinity,
                    color: const Color(0xFFF1F5F9),
                    child: Stack(
                      children: [
                        if (totalSlides > 0)
                          PageView.builder(
                            controller: _carouselController,
                            itemCount: totalSlides > 1 ? null : totalSlides,
                            onPageChanged: (pageIndex) =>
                                setState(() => _photoIndex = pageIndex % totalSlides),
                            itemBuilder: (_, pageIndex) {
                              final slideIndex = pageIndex % totalSlides;
                              if (slideIndex < photos.length) {
                                return GestureDetector(
                                  onTap: () => _openFullscreenGallery(photos, slideIndex),
                                  child: CachedNetworkImage(
                                    imageUrl: photos[slideIndex],
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                  ),
                                );
                              }
                              return _FrostedSummarySlideCard(
                                listing: item,
                                coverPhotoUrl: photos.first,
                                isFullScreen: false,
                              );
                            },
                          )
                        else
                          const Center(
                            child: Icon(Icons.directions_car, size: 64, color: Color(0xFF9CA3AF)),
                          ),
                        if (totalSlides > 1)
                          Positioned(
                            bottom: 12,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: List.generate(totalSlides, (i) {
                                  final active = i == _photoIndex;
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    margin: const EdgeInsets.symmetric(horizontal: 3),
                                    width: active ? 16 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: active
                                          ? Colors.white
                                          : Colors.white.withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                        if (totalSlides > 0)
                          Positioned(
                            bottom: 10,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                isSummarySlide
                                    ? '${_photoIndex + 1} / $totalSlides'
                                    : '${_photoIndex + 1} / $totalSlides • Tap to zoom',
                                style: const TextStyle(color: Colors.white, fontSize: 11),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '${item.mfgYear} ${item.brand} ${item.modelName}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(item.variantName != null && item.variantName!.trim().isNotEmpty) ? "${item.variantName!.trim()} • " : ""}${item.fuelType} • ${item.transmission} • $formattedKm',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, color: Color(0xFFF1F5F9)),
                ),
                Row(
                  children: [
                    const Text(
                      'Asking Price',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF374151),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formattedPrice,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0038A8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3-Column Overview Stats Card
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _PrimaryStatColumn(
                      icon: Icons.calendar_today_outlined,
                      label: 'Year',
                      value: '${item.mfgYear}',
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFE5E7EB)),
                  Expanded(
                    child: _PrimaryStatColumn(
                      icon: Icons.speed_rounded,
                      label: 'KM Driven',
                      value: formattedKm,
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFE5E7EB)),
                  Expanded(
                    child: _PrimaryStatColumn(
                      icon: item.fuelType.toLowerCase().contains('electric')
                          ? Icons.ev_station_outlined
                          : Icons.local_gas_station_outlined,
                      label: 'Fuel',
                      value: item.fuelType,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Secondary Specs Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                for (int i = 0; i < secondarySpecItems.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: secondarySpecItems[i]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: i + 1 < secondarySpecItems.length
                            ? secondarySpecItems[i + 1]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          if (item.features.length > 10) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Top Features',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: item.features.map((f) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: Color(0xFF111827),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              f,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F2937),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],

          if (item.description != null && item.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Seller Description',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.description!,
                    style: const TextStyle(fontSize: 14, color: Color(0xFF374151), height: 1.45),
                  ),
                ],
              ),
            ),
          ],

          if (item.dealerId == null && item.latitude != null && item.longitude != null) ...[
            const SizedBox(height: 12),
            _buildApproximateLocationCard(item),
            const SizedBox(height: 10),
          ] else
            const SizedBox(height: 12),
          // Seller Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: item.isDealer ? _buildDealerCard(item) : _buildIndividualCard(item),
          ),
        ],
      ),
    );
  }

  Widget _buildApproximateLocationCard(UsedVehicleListing item) {
    final lat = item.latitude!;
    final lng = item.longitude!;
    final loc = (item.locality ?? '').trim();
    final areaLabel = '${loc.isNotEmpty ? '$loc, ' : ''}${item.city}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 115,
              width: double.infinity,
              child: Container(
                color: const Color(0xFFE5E7EB),
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: LatLng(lat, lng),
                    initialZoom: 13.5,
                    backgroundColor: const Color(0xFFE5E7EB),
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.none,
                    ),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.torqx.consumer',
                    ),
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: LatLng(lat, lng),
                          radius: 38,
                          color: const Color(0xFF0038A8).withValues(alpha: 0.14),
                          borderColor: const Color(0xFF0038A8).withValues(alpha: 0.45),
                          borderStrokeWidth: 1.5,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: areaLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                    fontSize: 12.5,
                  ),
                ),
                const TextSpan(
                  text: ' · Location is approximate',
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF6B7280),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildIndividualCard(UsedVehicleListing item) {
    final hasPhone = item.contactPhone != null && item.contactPhone!.isNotEmpty;
    final avatarUrl = (item.sellerAvatarUrl ?? '').trim();
    return Row(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: const Color(0xFFF3F4F6),
          child: avatarUrl.isNotEmpty
              ? ClipOval(
                  child: CachedNetworkImage(
                    imageUrl: avatarUrl,
                    width: 44,
                    height: 44,
                    memCacheWidth: 96,
                    memCacheHeight: 96,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const Icon(
                      Icons.person_outline_rounded,
                      color: Color(0xFF0038A8),
                    ),
                  ),
                )
              : const Icon(Icons.person_outline_rounded, color: Color(0xFF0038A8)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.sellerName ?? 'Vehicle Owner',
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
        ),
        if (hasPhone)
          FilledButton.tonalIcon(
            onPressed: () {
              if (!_phoneRevealed) {
                setState(() => _phoneRevealed = true);
              } else {
                _callPhone(item.contactPhone!);
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEFF6FF),
              foregroundColor: const Color(0xFF0038A8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            icon: const Icon(Icons.call_outlined, size: 16),
            label: Text(
              _phoneRevealed ? item.contactPhone! : 'Call',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
      ],
    );
  }

  Widget _buildDealerCard(UsedVehicleListing item) {
    final lat = item.branchLatitude ?? item.latitude;
    final lng = item.branchLongitude ?? item.longitude;
    final hasLocation = lat != null && lng != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFFF3F4F6),
              child: (item.dealerLogoUrl ?? '').isNotEmpty
                  ? ClipOval(
                      child: CachedNetworkImage(
                        imageUrl: item.dealerLogoUrl!,
                        width: 40,
                        height: 40,
                        memCacheWidth: 96,
                        memCacheHeight: 96,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => const Icon(
                          Icons.storefront_rounded,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                    )
                  : const Icon(Icons.storefront_rounded, color: Color(0xFF0038A8)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.dealershipName ?? 'Dealership',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const Text(
                    'Dealership Partner',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1F2937)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (item.branchName != null)
          Text(
            'Branch: ${item.branchName}${item.branchCity != null ? ' (${item.branchCity})' : ''}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        if (item.branchAddress != null && item.branchAddress!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(item.branchAddress!, style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
          ),
        if (hasLocation) ...[
          const SizedBox(height: 12),
          Container(
            height: 130,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Stack(
                children: [
                  Container(
                    color: const Color(0xFFE5E7EB),
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: LatLng(lat, lng),
                        initialZoom: 15.5,
                        backgroundColor: const Color(0xFFE5E7EB),
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.none,
                        ),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.torqx.consumer',
                        ),
                      ],
                    ),
                  ),
                  const IgnorePointer(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 22),
                        child: Icon(
                          Icons.location_on_rounded,
                          size: 36,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: Material(
                      color: Colors.white,
                      elevation: 2,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => launchUrl(
                          Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_rounded, size: 16, color: Color(0xFF0038A8)),
                              SizedBox(width: 4),
                              Text(
                                'Open in Maps',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FrostedSummarySlideCard extends StatelessWidget {
  final UsedVehicleListing listing;
  final String coverPhotoUrl;
  final bool isFullScreen;

  const _FrostedSummarySlideCard({
    required this.listing,
    required this.coverPhotoUrl,
    this.isFullScreen = false,
  });

  String _ownerLabel(int n) {
    if (n == 1) return '1st Owner';
    if (n == 2) return '2nd Owner';
    if (n == 3) return '3rd Owner';
    return '${n}th Owner';
  }

  @override
  Widget build(BuildContext context) {
    final hasFeatures = listing.features.isNotEmpty;
    final top = listing.features.take(10).toList();
    final colorText =
        (listing.color != null && listing.color!.trim().isNotEmpty)
            ? listing.color!.trim()
            : 'Standard';

    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5),
            child: CachedNetworkImage(
              imageUrl: coverPhotoUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xD91F2937), Color(0xEB111827)],
            ),
          ),
        ),
        Padding(
          padding: isFullScreen
              ? const EdgeInsets.all(22)
              : const EdgeInsets.fromLTRB(18, 16, 18, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                hasFeatures ? 'Top Features' : 'Key Highlights',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isFullScreen ? 20 : 18,
                  fontWeight: FontWeight.w800,
                  shadows: const [
                    Shadow(
                      color: Colors.black45,
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (hasFeatures)
                for (int i = 0; i < top.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _featureCheckItem(top[i])),
                      const SizedBox(width: 10),
                      Expanded(
                        child: i + 1 < top.length
                            ? _featureCheckItem(top[i + 1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ]
              else ...[
                Row(
                  children: [
                    Expanded(child: _summaryHighlightCell('Year', '${listing.mfgYear}')),
                    const SizedBox(width: 16),
                    Expanded(child: _summaryHighlightCell('Fuel Type', listing.fuelType)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _summaryHighlightCell(
                        'Ownership',
                        _ownerLabel(listing.ownerNumber),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: _summaryHighlightCell('Color', colorText)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryHighlightCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFE5E7EB),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            shadows: [
              Shadow(
                color: Colors.black45,
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _featureCheckItem(String label) {
    return Row(
      children: [
        const Icon(Icons.check_rounded, color: Color(0xFFD1D5DB), size: 16),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              shadows: [
                Shadow(
                  color: Colors.black45,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _PrimaryStatColumn extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _PrimaryStatColumn({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: const Color(0xFF6B7280)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF6B7280),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
      ],
    );
  }
}

class _SpecCell extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SpecCell({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: const Color(0xFF6B7280)),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _UsedVehicleFullScreenGallery extends StatefulWidget {
  final UsedVehicleListing listing;
  final List<String> photoUrls;
  final int initialIndex;
  final String vehicleTitle;

  const _UsedVehicleFullScreenGallery({
    required this.listing,
    required this.photoUrls,
    required this.initialIndex,
    required this.vehicleTitle,
  });

  @override
  State<_UsedVehicleFullScreenGallery> createState() =>
      _UsedVehicleFullScreenGalleryState();
}

class _UsedVehicleFullScreenGalleryState
    extends State<_UsedVehicleFullScreenGallery>
    with SingleTickerProviderStateMixin {
  late final PageController _pageCtrl;
  final TransformationController _transformCtrl = TransformationController();
  late final AnimationController _zoomAnimCtrl;
  Animation<Matrix4>? _zoomAnimation;

  late int _activeIndex;
  bool _isZoomed = false;
  TapDownDetails? _doubleTapDetails;

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.initialIndex.clamp(0, widget.photoUrls.length - 1);
    _pageCtrl = PageController(initialPage: _activeIndex);
    _zoomAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _transformCtrl.value = _zoomAnimation!.value;
        }
      });
    _transformCtrl.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    _zoomAnimCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _transformCtrl.value.getMaxScaleOnAxis() > 1.05;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _animateToMatrix(Matrix4 target) {
    _zoomAnimation = Matrix4Tween(
      begin: _transformCtrl.value,
      end: target,
    ).animate(CurvedAnimation(parent: _zoomAnimCtrl, curve: Curves.easeOutCubic));
    _zoomAnimCtrl.forward(from: 0);
  }

  void _resetZoom() {
    _animateToMatrix(Matrix4.identity());
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _resetZoom();
      return;
    }
    final pos = _doubleTapDetails?.localPosition;
    const scale = 2.5;
    final target = Matrix4.diagonal3Values(scale, scale, 1.0);
    if (pos != null) {
      target.setTranslationRaw(
        -pos.dx * (scale - 1),
        -pos.dy * (scale - 1),
        0.0,
      );
    }
    _animateToMatrix(target);
  }

  @override
  Widget build(BuildContext context) {
    final totalItems = widget.photoUrls.isNotEmpty ? widget.photoUrls.length + 1 : 0;
    final isOnSummary =
        widget.photoUrls.isNotEmpty && _activeIndex == widget.photoUrls.length;

    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageCtrl,
            physics: _isZoomed
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            itemCount: totalItems,
            onPageChanged: (idx) {
              _transformCtrl.value = Matrix4.identity();
              setState(() {
                _activeIndex = idx;
                _isZoomed = false;
              });
            },
            itemBuilder: (_, idx) {
              if (idx == widget.photoUrls.length) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: _FrostedSummarySlideCard(
                          listing: widget.listing,
                          coverPhotoUrl: widget.photoUrls.first,
                          isFullScreen: true,
                        ),
                      ),
                    ),
                  ),
                );
              }
              return GestureDetector(
                onDoubleTapDown: (d) => _doubleTapDetails = d,
                onDoubleTap: _handleDoubleTap,
                child: InteractiveViewer(
                  transformationController: idx == _activeIndex ? _transformCtrl : null,
                  minScale: 1.0,
                  maxScale: 4.0,
                  panEnabled: _isZoomed,
                  child: Center(
                    child: CachedNetworkImage(
                      imageUrl: widget.photoUrls[idx],
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: double.infinity,
                      placeholder: (_, _) => const Center(
                        child: TorqxMuscleCarLoader(
                          message: 'Loading photo...',
                          textColor: Colors.white,
                        ),
                      ),
                      errorWidget: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          // Top Overlay Bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC090D16), Colors.transparent],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                  child: Row(
                    children: [
                      Material(
                        color: Colors.white.withValues(alpha: 0.14),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(context).pop(),
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.vehicleTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${_activeIndex + 1} / $totalItems',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Bottom Thumbnail Filmstrip & Zoom Hint
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xDD090D16)],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 18, 0, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isZoomed)
                        Material(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(99),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: _resetZoom,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.zoom_out_map_rounded,
                                    color: Colors.white,
                                    size: 15,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Reset Zoom',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else if (!isOnSummary)
                        const Text(
                          'Pinch or double-tap to zoom',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      if (totalItems > 1) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 62,
                          child: Center(
                            child: ListView.separated(
                              shrinkWrap: true,
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              itemCount: totalItems,
                              separatorBuilder: (_, _) => const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final active = i == _activeIndex;
                                final isSummaryThumb = i == widget.photoUrls.length;
                                return GestureDetector(
                                  onTap: () {
                                    _resetZoom();
                                    _pageCtrl.animateToPage(
                                      i,
                                      duration: const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                    );
                                  },
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 180),
                                    opacity: active ? 1.0 : 0.55,
                                    child: Container(
                                      width: 56,
                                      height: 56,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: active
                                              ? const Color(0xFFD1D5DB)
                                              : Colors.transparent,
                                          width: 2.2,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: isSummaryThumb
                                            ? Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  ImageFiltered(
                                                    imageFilter: ImageFilter.blur(
                                                      sigmaX: 2.5,
                                                      sigmaY: 2.5,
                                                    ),
                                                    child: CachedNetworkImage(
                                                      imageUrl: widget.photoUrls.first,
                                                      fit: BoxFit.cover,
                                                    ),
                                                  ),
                                                  Container(
                                                    color: const Color(0xAA111827),
                                                    alignment: Alignment.center,
                                                    child: Icon(
                                                      widget.listing.features.isNotEmpty
                                                          ? Icons.checklist_rounded
                                                          : Icons.info_outline_rounded,
                                                      color: Colors.white,
                                                      size: 22,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : CachedNetworkImage(
                                                imageUrl: widget.photoUrls[i],
                                                fit: BoxFit.cover,
                                              ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
