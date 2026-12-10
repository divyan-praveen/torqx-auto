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
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text('${initialIndex + 1} / ${photos.length}'),
          ),
          body: PageView.builder(
            controller: PageController(initialPage: initialIndex),
            itemCount: photos.length,
            itemBuilder: (_, idx) => InteractiveViewer(
              child: Center(
                child: CachedNetworkImage(imageUrl: photos[idx], fit: BoxFit.contain),
              ),
            ),
          ),
        ),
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
                      return _buildSummarySlide(item, photos.first);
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
  Widget _buildSummarySlide(UsedVehicleListing item, String coverUrl) {
    final hasFeatures = item.features.isNotEmpty;
    final top = item.features.take(10).toList();
    final colorText =
        (item.color != null && item.color!.trim().isNotEmpty) ? item.color!.trim() : 'Standard';

    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5),
            child: CachedNetworkImage(
              imageUrl: coverUrl,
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
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                hasFeatures ? 'Top Features' : 'Key Highlights',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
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
                    Expanded(child: _summaryHighlightCell('Year', '${item.mfgYear}')),
                    const SizedBox(width: 16),
                    Expanded(child: _summaryHighlightCell('Fuel Type', item.fuelType)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _summaryHighlightCell('Ownership', _ownerLabel(item.ownerNumber))),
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
