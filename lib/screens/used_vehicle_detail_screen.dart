import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/used_marketplace_service.dart';
import 'dealer_portal_screen.dart';
import 'used_chat_thread_screen.dart';

class UsedVehicleDetailScreen extends StatefulWidget {
  final int listingId;

  const UsedVehicleDetailScreen({super.key, required this.listingId});

  @override
  State<UsedVehicleDetailScreen> createState() => _UsedVehicleDetailScreenState();
}

class _UsedVehicleDetailScreenState extends State<UsedVehicleDetailScreen> {
  bool _loading = true;
  String? _error;
  UsedVehicleListing? _listing;
  PageController? _carouselController;
  int _photoIndex = 0;
  bool _phoneRevealed = false;
  bool _actionBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _carouselController?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final item = await UsedMarketplaceService.instance.fetchListingDetail(widget.listingId);
      if (mounted) {
        final totalSlides = item.photoUrls.isNotEmpty ? item.photoUrls.length + 1 : 0;
        if (totalSlides > 1 && _carouselController == null) {
          _carouselController = PageController(initialPage: totalSlides * 1000);
        }
        setState(() {
          _listing = item;
          _photoIndex = 0;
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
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

    final specItems = <Widget>[
      _SpecCell(label: 'Year', value: '${item.mfgYear}'),
      _SpecCell(label: 'KM Driven', value: formatKmDriven(item.kmDriven)),
      _SpecCell(label: 'Fuel Type', value: item.fuelType),
      _SpecCell(label: 'Transmission', value: item.transmission),
      _SpecCell(label: 'Ownership', value: _ownerLabel(item.ownerNumber)),
      _SpecCell(label: 'RTO', value: item.maskedPlate ?? item.registrationRto ?? 'N/A'),
      if (item.color != null && item.color!.trim().isNotEmpty)
        _SpecCell(label: 'Color', value: item.color!.trim()),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(item.displayTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _actionBusy ? null : _showOfferDialog,
                  icon: const Icon(Icons.local_offer_outlined, size: 18),
                  label: const Text('Make an Offer'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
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
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        children: [
          Container(
            height: 260,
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
                    bottom: 14,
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
                    bottom: 12,
                    right: 12,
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
                        style: const TextStyle(color: Colors.white, fontSize: 11.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (item.isAdminVerified)
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_rounded, size: 14, color: Color(0xFF059669)),
                            SizedBox(width: 4),
                            Text(
                              'Verified',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF047857)),
                            ),
                          ],
                        ),
                      ),
                    Text(
                      item.locality != null && item.locality!.isNotEmpty
                          ? '${item.locality}, ${item.city}'
                          : item.city,
                      style: const TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.mfgYear} ${item.displayTitle}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  formatUsedRupees(item.askingPrice),
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0038A8),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  color: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        for (int i = 0; i < specItems.length; i += 2) ...[
                          if (i > 0) const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: specItems[i]),
                              const SizedBox(width: 12),
                              Expanded(
                                child: i + 1 < specItems.length
                                    ? specItems[i + 1]
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (item.features.length > 10) ...[
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    color: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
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
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      size: 14,
                                      color: Color(0xFF0038A8),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      f,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1E3A8A),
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
                  ),
                ],
                if (item.description != null && item.description!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Seller Description', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(item.description!, style: const TextStyle(fontSize: 14, color: Color(0xFF374151), height: 1.45)),
                ],
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  color: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: item.isDealer ? _buildDealerCard(item) : _buildIndividualCard(item),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIndividualCard(UsedVehicleListing item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFECFDF5),
              child: Icon(Icons.person_outline, color: Color(0xFF047857)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.sellerName ?? 'Vehicle Owner',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        if (item.contactPhone != null && item.contactPhone!.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                if (!_phoneRevealed) {
                  setState(() => _phoneRevealed = true);
                } else {
                  _callPhone(item.contactPhone!);
                }
              },
              icon: const Icon(Icons.call_outlined, size: 18),
              label: Text(_phoneRevealed ? 'Call ${item.contactPhone}' : 'Tap to View / Call Number'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDealerCard(UsedVehicleListing item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFEFF6FF),
              child: Icon(Icons.storefront_rounded, color: Color(0xFF1D4ED8)),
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
                  Text(
                    item.dealerIsVerified ? 'Verified Dealer' : 'Dealership Partner',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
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
        const SizedBox(height: 10),
        if (item.contactPhone != null && item.contactPhone!.isNotEmpty)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _callPhone(item.contactPhone!),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: Text('Call Branch: ${item.contactPhone}'),
            ),
          ),
        if (item.dealerId != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DealerStorefrontScreen(dealerId: item.dealerId!),
                  ),
                );
              },
              child: Text('View All Vehicles at ${item.dealershipName ?? 'Dealership'} ›'),
            ),
          ),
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
              colors: [Color(0x880038A8), Color(0xAA0A235C)],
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
            color: Color(0xFFBFDBFE),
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
        const Icon(Icons.check_rounded, color: Color(0xFF93C5FD), size: 16),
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

class _SpecCell extends StatelessWidget {
  final String label;
  final String value;

  const _SpecCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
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
                        child: CircularProgressIndicator(color: Colors.white54),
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
                          color: const Color(0xFF0038A8),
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
                                              ? const Color(0xFF38BDF8)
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
                                                    color: const Color(0xAA0038A8),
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
