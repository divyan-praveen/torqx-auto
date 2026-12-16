import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/used_marketplace_service.dart';
import '../widgets/location_picker_map_sheet.dart';
import '../widgets/sell_vehicle_type_dialog.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'used_vehicle_detail_screen.dart';

class DealerPortalScreen extends StatefulWidget {
  const DealerPortalScreen({super.key});

  @override
  State<DealerPortalScreen> createState() => _DealerPortalScreenState();
}

class _DealerPortalScreenState extends State<DealerPortalScreen> {
  bool _loading = true;
  String? _error;
  DealerProfile? _dealer;
  List<DealerBranch> _branches = [];

  // Registration form controllers
  final _regFormKey = GlobalKey<FormState>();
  final _dealerNameCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _branchNameCtrl = TextEditingController();
  final _pincodeCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _showBranchPhone = true;
  bool _registering = false;
  bool _lookingUpPincode = false;
  bool _cityStateLocked = false;
  String? _pincodeWarning;
  double? _branchLat;
  double? _branchLng;
  bool _fetchingGps = false;
  String? _gpsError;
  final _picker = ImagePicker();

  // Dealership logo + live GSTIN verification state
  String? _logoUrl;
  bool _uploadingLogo = false;
  bool _verifyingGstin = false;
  bool _gstVerified = false;
  String? _verifiedGstin;
  String? _gstLegalName;
  String? _gstRegisteredAddress;
  String? _gstError;

  static final RegExp _gstinRegex = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
  );

  @override
  void initState() {
    super.initState();
    _initUserPhoneAndGps();
    _load();
  }

  Future<void> _initUserPhoneAndGps() async {
    final user = AuthService.instance.currentUserNotifier.value ??
        await AuthService.instance.getUser();
    if (!mounted) return;
    if ((user?.phone ?? '').trim().isNotEmpty && _phoneCtrl.text.trim().isEmpty) {
      setState(() => _phoneCtrl.text = user!.phone!.trim());
    }
    _captureCurrentGpsForForm(silent: true);
  }

  @override
  void dispose() {
    _dealerNameCtrl.dispose();
    _gstinCtrl.dispose();
    _branchNameCtrl.dispose();
    _pincodeCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await UsedMarketplaceService.instance.fetchMyDealership();
      if (mounted) {
        setState(() {
          _dealer = res.dealer;
          _branches = res.branches;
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

  Future<void> _pickAndUploadLogo({
    required void Function(String? url) onUploaded,
    void Function(bool loading)? onLoadingChanged,
  }) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Dealership Logo (Optional)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined, color: Color(0xFF0038A8)),
                title: const Text('Take Photo (Camera)'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: Color(0xFF0038A8)),
                title: const Text('Choose from Gallery'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;

    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
      if (picked == null) return;
      onLoadingChanged?.call(true);
      final bytes = await picked.readAsBytes();
      final url = await UsedMarketplaceService.instance.uploadDealerLogo(
        bytes,
        picked.name,
      );
      if (!mounted) return;
      onUploaded(url);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dealership logo uploaded!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      onLoadingChanged?.call(false);
    }
  }

  Future<void> _verifyGstinForForm(String raw) async {
    final clean = raw.trim().toUpperCase();
    if (!_gstinRegex.hasMatch(clean)) {
      setState(() {
        _gstVerified = false;
        _verifiedGstin = null;
        _gstLegalName = null;
        _gstRegisteredAddress = null;
        _gstError = 'Enter a valid 15-character GSTIN';
      });
      return;
    }
    if (_verifyingGstin || (_gstVerified && _verifiedGstin == clean)) return;
    setState(() {
      _verifyingGstin = true;
      _gstError = null;
    });
    try {
      final res = await UsedMarketplaceService.instance.verifyGstin(clean);
      if (!mounted) return;
      setState(() {
        _gstVerified = true;
        _verifiedGstin = res.gstin;
        _gstLegalName = res.legalName;
        _gstRegisteredAddress = res.address;
        _gstError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gstVerified = false;
        _verifiedGstin = null;
        _gstLegalName = null;
        _gstRegisteredAddress = null;
        _gstError = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _verifyingGstin = false);
    }
  }

  Widget _buildLogoPickerRow({
    required String? logoUrl,
    required bool uploading,
    required VoidCallback onPick,
    VoidCallback? onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: const Color(0xFFE0E7FF),
            child: uploading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : (logoUrl ?? '').isNotEmpty
                    ? ClipOval(
                        child: CachedNetworkImage(
                          imageUrl: logoUrl!,
                          width: 52,
                          height: 52,
                          memCacheWidth: 96,
                          memCacheHeight: 96,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const Icon(
                            Icons.storefront_rounded,
                            color: Color(0xFF0038A8),
                          ),
                        ),
                      )
                    : const Icon(
                        Icons.storefront_rounded,
                        color: Color(0xFF0038A8),
                      ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Dealership Logo (Optional)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  (logoUrl ?? '').isNotEmpty
                      ? 'Shown on your verified listing badge'
                      : 'Upload a small square logo for your showroom',
                  style: const TextStyle(color: Color(0xFF6B7280), fontSize: 11.5),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: uploading ? null : onPick,
            child: Text((logoUrl ?? '').isNotEmpty ? 'Change' : 'Upload'),
          ),
          if ((logoUrl ?? '').isNotEmpty && onRemove != null)
            IconButton(
              tooltip: 'Remove Logo',
              onPressed: uploading ? null : onRemove,
              icon: const Icon(Icons.close, size: 18, color: Color(0xFF6B7280)),
            ),
        ],
      ),
    );
  }

  Widget _buildGstVerifiedCard({
    required String? legalName,
    required String? registeredAddress,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.verified_rounded, size: 16, color: Color(0xFF16A34A)),
              SizedBox(width: 6),
              Text(
                'GST Verified Details',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF065F46),
                ),
              ),
            ],
          ),
          if ((legalName ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Legal Name: $legalName',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF064E3B),
              ),
            ),
          ],
          if ((registeredAddress ?? '').isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Registered Address: $registeredAddress',
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF047857),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<({String? city, String? state, String? warning})> _fetchPincodeInfo(
    String pin,
  ) async {
    try {
      final resp = await http
          .get(Uri.parse('https://api.postalpincode.in/pincode/$pin'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List && decoded.isNotEmpty && decoded[0] is Map) {
          final first = decoded[0] as Map;
          final status = (first['Status'] ?? '').toString();
          final postOffices = first['PostOffice'];
          if (status == 'Success' && postOffices is List && postOffices.isNotEmpty) {
            final po = postOffices[0] as Map;
            final district = (po['District'] ?? '').toString().trim();
            final division = (po['Division'] ?? '').toString().trim();
            final state = (po['State'] ?? '').toString().trim();
            final resolvedCity = district.isNotEmpty ? district : division;
            if (resolvedCity.isNotEmpty || state.isNotEmpty) {
              return (city: resolvedCity, state: state, warning: null);
            }
          }
        }
      }
      return (
        city: null,
        state: null,
        warning: 'PIN not found — please enter City & State manually',
      );
    } catch (_) {
      return (
        city: null,
        state: null,
        warning: 'Could not verify PIN — please enter City & State manually',
      );
    }
  }

  Future<({double? lat, double? lng, String? error})> _fetchDeviceGps() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        return (lat: null, lng: null, error: 'Location services are disabled.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return (lat: null, lng: null, error: 'Location permission denied.');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      return (lat: pos.latitude, lng: pos.longitude, error: null);
    } catch (_) {
      return (lat: null, lng: null, error: 'Unable to get GPS location.');
    }
  }

  Future<void> _lookupPincodeForForm(String pin) async {
    setState(() {
      _lookingUpPincode = true;
      _pincodeWarning = null;
    });
    final res = await _fetchPincodeInfo(pin);
    if (!mounted) return;
    setState(() {
      _lookingUpPincode = false;
      if (res.city != null && res.state != null) {
        _cityCtrl.text = res.city!;
        _stateCtrl.text = res.state!;
        _cityStateLocked = true;
        _pincodeWarning = null;
      } else {
        _cityStateLocked = false;
        _pincodeWarning = res.warning;
      }
    });
  }

  Future<void> _captureCurrentGpsForForm({bool silent = false}) async {
    if (_fetchingGps) return;
    setState(() {
      _fetchingGps = true;
      _gpsError = null;
    });
    final res = await _fetchDeviceGps();
    if (!mounted) return;
    setState(() {
      _fetchingGps = false;
      if (res.lat != null && res.lng != null) {
        _branchLat = res.lat;
        _branchLng = res.lng;
        _gpsError = null;
      } else if (!silent) {
        _gpsError = res.error;
      }
    });
  }

  Future<void> _pickOnMapForForm() async {
    final picked = await LocationPickerMapSheet.show(
      context,
      initialLat: _branchLat,
      initialLng: _branchLng,
      initialCity: _cityCtrl.text.trim(),
      initialLocality: _addressCtrl.text.trim(),
      title: 'Pin Showroom Location',
      confirmLabel: 'Confirm Showroom Location',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _branchLat = picked.latitude;
      _branchLng = picked.longitude;
      _gpsError = null;
    });
  }

  Widget _buildLocationPinCard({
    required double? lat,
    required double? lng,
    required bool fetchingGps,
    required String? gpsError,
    required VoidCallback onUseGps,
    required VoidCallback onPickMap,
  }) {
    final hasPin = lat != null && lng != null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  color: Color(0xFFECFDF5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.my_location_rounded,
                  size: 16,
                  color: Color(0xFF059669),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Location Coordinates',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      hasPin
                          ? '${lat.toStringAsFixed(5)}° N, ${lng.toStringAsFixed(5)}° E'
                          : 'Tap Use GPS or Adjust Pin',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: hasPin ? const Color(0xFF059669) : const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              if (fetchingGps)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (hasPin)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF059669),
                  size: 20,
                ),
            ],
          ),
          if ((gpsError ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              gpsError!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626)),
            ),
          ],
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 145,
              width: double.infinity,
              child: Stack(
                children: [
                  if (hasPin)
                    Container(
                      color: const Color(0xFFE5E7EB),
                      child: FlutterMap(
                        key: ValueKey('${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}'),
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
                    )
                  else
                    Container(
                      color: const Color(0xFFE5E7EB),
                      alignment: Alignment.center,
                      child: Text(
                        fetchingGps ? 'Fetching GPS location...' : 'No location selected yet',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF4B5563),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (hasPin)
                    const IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 24),
                          child: Icon(
                            Icons.location_on_rounded,
                            size: 38,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: Colors.white,
                          elevation: 2,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: fetchingGps ? null : onUseGps,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.my_location_rounded, size: 14, color: Color(0xFF0038A8)),
                                  SizedBox(width: 4),
                                  Text(
                                    'Use GPS',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0038A8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Material(
                          color: const Color(0xFF0038A8),
                          elevation: 2,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: onPickMap,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.open_in_full_rounded, size: 14, color: Colors.white),
                                  SizedBox(width: 4),
                                  Text(
                                    'Adjust Pin',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _registerDealership() async {
    if (!_regFormKey.currentState!.validate()) return;
    if (_branchLat == null || _branchLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please capture GPS or pick your showroom location on the map.'),
        ),
      );
      return;
    }
    setState(() => _registering = true);
    try {
      final cleanGstin = _gstinCtrl.text.trim().toUpperCase();
      final isGstVerified = _gstVerified && _verifiedGstin == cleanGstin && cleanGstin.isNotEmpty;
      await UsedMarketplaceService.instance.registerDealership({
        'dealership_name': _dealerNameCtrl.text.trim(),
        if (cleanGstin.isNotEmpty) 'gstin': cleanGstin,
        'is_gst_verified': isGstVerified,
        if (isGstVerified && _gstLegalName != null) 'gst_legal_name': _gstLegalName,
        if (isGstVerified && _gstRegisteredAddress != null)
          'gst_registered_address': _gstRegisteredAddress,
        if ((_logoUrl ?? '').isNotEmpty) 'logo_url': _logoUrl,
        'branch_name': _branchNameCtrl.text.trim(),
        'pincode': _pincodeCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        if (_stateCtrl.text.trim().isNotEmpty) 'state': _stateCtrl.text.trim(),
        'branch_address': _addressCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'latitude': _branchLat,
        'longitude': _branchLng,
        if (_phoneCtrl.text.trim().isNotEmpty) 'branch_phone': _phoneCtrl.text.trim(),
        'show_branch_phone': _showBranchPhone,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dealership registered!')),
        );
        _load();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _registering = false);
    }
  }

  Future<void> _openEditDealershipModal(DealerProfile dealer) async {
    final nameCtrl = TextEditingController(text: dealer.dealershipName);
    final gstinCtrl = TextEditingController(text: dealer.gstin ?? '');
    String? logoUrl = dealer.logoUrl;
    bool uploadingLogo = false;
    bool verifyingGstin = false;
    bool gstVerified = dealer.isGstVerified;
    String? verifiedGstin = dealer.isGstVerified ? (dealer.gstin ?? '').toUpperCase() : null;
    String? gstLegalName = dealer.gstLegalName;
    String? gstRegisteredAddress = dealer.gstRegisteredAddress;
    String? gstError;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> verifyInModal(String raw) async {
            final clean = raw.trim().toUpperCase();
            if (!_gstinRegex.hasMatch(clean)) {
              setModalState(() {
                gstVerified = false;
                verifiedGstin = null;
                gstLegalName = null;
                gstRegisteredAddress = null;
                gstError = 'Enter a valid 15-character GSTIN';
              });
              return;
            }
            if (verifyingGstin || (gstVerified && verifiedGstin == clean)) return;
            setModalState(() {
              verifyingGstin = true;
              gstError = null;
            });
            try {
              final res = await UsedMarketplaceService.instance.verifyGstin(clean);
              if (!ctx.mounted) return;
              setModalState(() {
                gstVerified = true;
                verifiedGstin = res.gstin;
                gstLegalName = res.legalName;
                gstRegisteredAddress = res.address;
                gstError = null;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                gstVerified = false;
                verifiedGstin = null;
                gstLegalName = null;
                gstRegisteredAddress = null;
                gstError = e.toString().replaceFirst('Exception: ', '');
              });
            } finally {
              if (ctx.mounted) setModalState(() => verifyingGstin = false);
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Edit Dealership Details',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  _buildLogoPickerRow(
                    logoUrl: logoUrl,
                    uploading: uploadingLogo,
                    onPick: () => _pickAndUploadLogo(
                      onUploaded: (url) => setModalState(() => logoUrl = url),
                      onLoadingChanged: (v) {
                        if (ctx.mounted) setModalState(() => uploadingLogo = v);
                      },
                    ),
                    onRemove: () => setModalState(() => logoUrl = null),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dealership Name *',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: gstinCtrl,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 15,
                    onChanged: (val) {
                      final clean = val.trim().toUpperCase();
                      if (gstVerified && verifiedGstin != clean) {
                        setModalState(() {
                          gstVerified = false;
                          verifiedGstin = null;
                          gstLegalName = null;
                          gstRegisteredAddress = null;
                        });
                      } else if (gstError != null) {
                        setModalState(() => gstError = null);
                      }
                      if (_gstinRegex.hasMatch(clean)) {
                        verifyInModal(clean);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'GSTIN (Optional)',
                      counterText: '',
                      errorText: gstError,
                      border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      suffixIcon: verifyingGstin
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : (gstVerified && verifiedGstin == gstinCtrl.text.trim().toUpperCase())
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 18),
                                      SizedBox(width: 4),
                                      Text(
                                        'Verified',
                                        style: TextStyle(
                                          color: Color(0xFF16A34A),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : TextButton(
                                  onPressed: () => verifyInModal(gstinCtrl.text),
                                  child: const Text('Verify'),
                                ),
                    ),
                  ),
                  if (gstVerified && verifiedGstin == gstinCtrl.text.trim().toUpperCase())
                    _buildGstVerifiedCard(
                      legalName: gstLegalName,
                      registeredAddress: gstRegisteredAddress,
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      final cleanGstin = gstinCtrl.text.trim().toUpperCase();
                      final isGstVerified = gstVerified && verifiedGstin == cleanGstin && cleanGstin.isNotEmpty;
                      try {
                        await UsedMarketplaceService.instance.updateDealership(dealer.id, {
                          'dealership_name': nameCtrl.text.trim(),
                          'gstin': cleanGstin.isEmpty ? null : cleanGstin,
                          'is_gst_verified': isGstVerified,
                          'gst_legal_name': isGstVerified ? gstLegalName : null,
                          'gst_registered_address': isGstVerified ? gstRegisteredAddress : null,
                          'logo_url': logoUrl,
                        });
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
                          );
                        }
                      }
                    },
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0038A8)),
                    child: const Text('Save Dealership'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _openBranchEditor({DealerBranch? existing}) async {
    final user = AuthService.instance.currentUserNotifier.value ??
        await AuthService.instance.getUser();
    if (!mounted) return;
    final accountPhone = (user?.phone ?? '').trim();
    final nameCtrl = TextEditingController(text: existing?.branchName ?? '');
    final pinCtrl = TextEditingController(text: existing?.pincode ?? '');
    final cityCtrl = TextEditingController(text: existing?.city ?? '');
    final stateCtrl = TextEditingController(text: existing?.state ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final phoneCtrl = TextEditingController(
      text: accountPhone.isNotEmpty ? accountPhone : (existing?.branchPhone ?? ''),
    );
    final mgrCtrl = TextEditingController(
      text: existing?.managerPhone ?? existing?.managerEmail ?? '',
    );
    bool showPhone = existing?.showBranchPhone ?? true;
    bool lookingUpPin = false;
    bool cityStateLocked = (existing?.pincode ?? '').length == 6 &&
        (existing?.city ?? '').isNotEmpty;
    String? pinWarning;
    double? lat = existing?.latitude;
    double? lng = existing?.longitude;
    bool fetchingGps = false;
    String? gpsError;
    bool autoGpsTriggered = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!autoGpsTriggered && lat == null && lng == null) {
            autoGpsTriggered = true;
            Future.microtask(() async {
              if (!ctx.mounted) return;
              setModalState(() => fetchingGps = true);
              final res = await _fetchDeviceGps();
              if (!ctx.mounted) return;
              setModalState(() {
                fetchingGps = false;
                if (res.lat != null && res.lng != null) {
                  lat = res.lat;
                  lng = res.lng;
                }
              });
            });
          }

          Future<void> lookupPin(String pin) async {
            setModalState(() {
              lookingUpPin = true;
              pinWarning = null;
            });
            final res = await _fetchPincodeInfo(pin);
            if (!ctx.mounted) return;
            setModalState(() {
              lookingUpPin = false;
              if (res.city != null && res.state != null) {
                cityCtrl.text = res.city!;
                stateCtrl.text = res.state!;
                cityStateLocked = true;
                pinWarning = null;
              } else {
                cityStateLocked = false;
                pinWarning = res.warning;
              }
            });
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'Add Showroom Branch' : 'Edit Showroom Branch',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Branch Name * (e.g. Indiranagar HQ)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (val) {
                      if (val.length == 6) {
                        lookupPin(val);
                      } else if (cityStateLocked || pinWarning != null) {
                        setModalState(() {
                          cityStateLocked = false;
                          pinWarning = null;
                        });
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'PIN Code *',
                      counterText: '',
                      helperText: pinWarning,
                      helperStyle: const TextStyle(color: Color(0xFFD97706)),
                      border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      suffixIcon: lookingUpPin
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Branch Address * (Street, building, area)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: cityCtrl,
                          readOnly: cityStateLocked,
                          decoration: InputDecoration(
                            labelText: 'City *',
                            filled: cityStateLocked,
                            fillColor: cityStateLocked ? const Color(0xFFF3F4F6) : null,
                            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: stateCtrl,
                          readOnly: cityStateLocked,
                          decoration: InputDecoration(
                            labelText: 'State *',
                            filled: cityStateLocked,
                            fillColor: cityStateLocked ? const Color(0xFFF3F4F6) : null,
                            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Branch Phone *',
                      counterText: '',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Branch Phone to Logged-In Buyers'),
                    value: showPhone,
                    onChanged: (v) => setModalState(() => showPhone = v),
                  ),
                  const SizedBox(height: 6),
                  _buildLocationPinCard(
                    lat: lat,
                    lng: lng,
                    fetchingGps: fetchingGps,
                    gpsError: gpsError,
                    onUseGps: () async {
                      setModalState(() {
                        fetchingGps = true;
                        gpsError = null;
                      });
                      final res = await _fetchDeviceGps();
                      if (!ctx.mounted) return;
                      setModalState(() {
                        fetchingGps = false;
                        if (res.lat != null && res.lng != null) {
                          lat = res.lat;
                          lng = res.lng;
                        } else {
                          gpsError = res.error;
                        }
                      });
                    },
                    onPickMap: () async {
                      final picked = await LocationPickerMapSheet.show(
                        ctx,
                        initialLat: lat,
                        initialLng: lng,
                        initialCity: cityCtrl.text.trim(),
                        initialLocality: addrCtrl.text.trim(),
                        title: 'Pin Showroom Location',
                        confirmLabel: 'Confirm Showroom Location',
                      );
                      if (picked != null && ctx.mounted) {
                        setModalState(() {
                          lat = picked.latitude;
                          lng = picked.longitude;
                          gpsError = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: mgrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Assign Branch Manager (Phone or Email)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty ||
                          pinCtrl.text.trim().length != 6 ||
                          addrCtrl.text.trim().isEmpty ||
                          cityCtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Branch Name, 6-digit PIN, Address, and City are required.'),
                          ),
                        );
                        return;
                      }
                      if (phoneCtrl.text.trim().length != 10) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Please enter a valid 10-digit Branch Phone number.'),
                          ),
                        );
                        return;
                      }
                      if (lat == null || lng == null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Please capture GPS or pick the showroom location on the map.'),
                          ),
                        );
                        return;
                      }
                      try {
                        await UsedMarketplaceService.instance.saveBranch(
                          branchId: existing?.id,
                          payload: {
                            'branch_name': nameCtrl.text.trim(),
                            'pincode': pinCtrl.text.trim(),
                            'city': cityCtrl.text.trim(),
                            'state': stateCtrl.text.trim(),
                            'branch_address': addrCtrl.text.trim(),
                            'address': addrCtrl.text.trim(),
                            'latitude': lat,
                            'longitude': lng,
                            if (phoneCtrl.text.trim().isNotEmpty)
                              'branch_phone': phoneCtrl.text.trim(),
                            'show_branch_phone': showPhone,
                            if (mgrCtrl.text.trim().isNotEmpty)
                              'manager_identifier': mgrCtrl.text.trim(),
                          },
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
                          );
                        }
                      }
                    },
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0038A8)),
                    child: const Text('Save Branch'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dealer Portal', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading dealer portal...'),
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
              : _dealer == null
                  ? _buildRegisterForm()
                  : _buildPortalDashboard(_dealer!),
    );
  }

  Widget _buildRegisterForm() {
    return Form(
      key: _regFormKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Register Your Dealership (Free)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'List unlimited used cars & bikes across multiple showroom branches in India.',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
          ),
          const SizedBox(height: 16),
          _buildLogoPickerRow(
            logoUrl: _logoUrl,
            uploading: _uploadingLogo,
            onPick: () => _pickAndUploadLogo(
              onUploaded: (url) => setState(() => _logoUrl = url),
              onLoadingChanged: (v) {
                if (mounted) setState(() => _uploadingLogo = v);
              },
            ),
            onRemove: () => setState(() => _logoUrl = null),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _dealerNameCtrl,
            decoration: const InputDecoration(labelText: 'Dealership Name *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _gstinCtrl,
            textCapitalization: TextCapitalization.characters,
            maxLength: 15,
            onChanged: (val) {
              final clean = val.trim().toUpperCase();
              if (_gstVerified && _verifiedGstin != clean) {
                setState(() {
                  _gstVerified = false;
                  _verifiedGstin = null;
                  _gstLegalName = null;
                  _gstRegisteredAddress = null;
                });
              } else if (_gstError != null) {
                setState(() => _gstError = null);
              }
              if (_gstinRegex.hasMatch(clean)) {
                _verifyGstinForForm(clean);
              }
            },
            decoration: InputDecoration(
              labelText: 'GSTIN (Optional)',
              counterText: '',
              errorText: _gstError,
              border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
              suffixIcon: _verifyingGstin
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : (_gstVerified && _verifiedGstin == _gstinCtrl.text.trim().toUpperCase())
                      ? const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 18),
                              SizedBox(width: 4),
                              Text(
                                'Verified',
                                style: TextStyle(
                                  color: Color(0xFF16A34A),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        )
                      : TextButton(
                          onPressed: () => _verifyGstinForForm(_gstinCtrl.text),
                          child: const Text('Verify'),
                        ),
            ),
          ),
          if (_gstVerified && _verifiedGstin == _gstinCtrl.text.trim().toUpperCase())
            _buildGstVerifiedCard(
              legalName: _gstLegalName,
              registeredAddress: _gstRegisteredAddress,
            ),
          const SizedBox(height: 16),
          const Text('Initial Showroom Branch', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _branchNameCtrl,
            decoration: const InputDecoration(labelText: 'Branch Name * (e.g. Indiranagar HQ)', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _pincodeCtrl,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (val) {
              if (val.length == 6) {
                _lookupPincodeForForm(val);
              } else if (_cityStateLocked || _pincodeWarning != null) {
                setState(() {
                  _cityStateLocked = false;
                  _pincodeWarning = null;
                });
              }
            },
            decoration: InputDecoration(
              labelText: 'PIN Code *',
              counterText: '',
              helperText: _pincodeWarning,
              helperStyle: const TextStyle(color: Color(0xFFD97706)),
              border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
              suffixIcon: _lookingUpPincode
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
            validator: (v) => (v == null || v.trim().length != 6) ? 'Enter 6-digit PIN' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _addressCtrl,
            decoration: const InputDecoration(
              labelText: 'Branch Address * (Street, building, area)',
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _cityCtrl,
                  readOnly: _cityStateLocked,
                  decoration: InputDecoration(
                    labelText: 'City *',
                    filled: _cityStateLocked,
                    fillColor: _cityStateLocked ? const Color(0xFFF3F4F6) : null,
                    border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _stateCtrl,
                  readOnly: _cityStateLocked,
                  decoration: InputDecoration(
                    labelText: 'State *',
                    filled: _cityStateLocked,
                    fillColor: _cityStateLocked ? const Color(0xFFF3F4F6) : null,
                    border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Branch Phone *',
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
            ),
            validator: (v) =>
                (v == null || v.trim().length != 10) ? 'Enter 10-digit phone' : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show Branch Phone to Logged-In Buyers'),
            value: _showBranchPhone,
            onChanged: (v) => setState(() => _showBranchPhone = v),
          ),
          const SizedBox(height: 6),
          _buildLocationPinCard(
            lat: _branchLat,
            lng: _branchLng,
            fetchingGps: _fetchingGps,
            gpsError: _gpsError,
            onUseGps: () => _captureCurrentGpsForForm(),
            onPickMap: _pickOnMapForForm,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _registering ? null : _registerDealership,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0038A8),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: _registering
                ? const TorqxMuscleCarLoader(compact: true, height: 24)
                : const Text('Register Dealership'),
          ),
        ],
      ),
    );
  }

  Widget _buildPortalDashboard(DealerProfile dealer) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: const Color(0xFFE0E7FF),
                      child: (dealer.logoUrl ?? '').isNotEmpty
                          ? ClipOval(
                              child: CachedNetworkImage(
                                imageUrl: dealer.logoUrl!,
                                width: 44,
                                height: 44,
                                memCacheWidth: 96,
                                memCacheHeight: 96,
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => const Icon(
                                  Icons.storefront_rounded,
                                  color: Color(0xFF0038A8),
                                ),
                              ),
                            )
                          : const Icon(Icons.storefront_rounded, color: Color(0xFF0038A8)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        dealer.dealershipName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (dealer.isGstVerified)
                      const Chip(
                        avatar: Icon(Icons.verified_rounded, size: 16, color: Color(0xFF16A34A)),
                        label: Text(
                          'GST Verified',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF065F46), fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: Color(0xFFECFDF5),
                      )
                    else if (dealer.isVerified)
                      const Chip(
                        label: Text('Verified Dealer', style: TextStyle(fontSize: 11.5, color: Color(0xFF1D4ED8))),
                        backgroundColor: Color(0xFFEFF6FF),
                      ),
                  ],
                ),
                if (dealer.gstin != null && dealer.gstin!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('GSTIN: ${dealer.gstin}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
                ],
                if (dealer.isGstVerified &&
                    ((dealer.gstLegalName ?? '').isNotEmpty ||
                        (dealer.gstRegisteredAddress ?? '').isNotEmpty))
                  _buildGstVerifiedCard(
                    legalName: dealer.gstLegalName,
                    registeredAddress: dealer.gstRegisteredAddress,
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => showSellVehicleTypeDialog(
                        context,
                        initialDealerId: dealer.id,
                        initialBranchId: _branches.isNotEmpty ? _branches.first.id : null,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0038A8),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('List Vehicle'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DealerStorefrontScreen(dealerId: dealer.id),
                          ),
                        );
                      },
                      icon: const Icon(Icons.storefront_outlined, size: 18),
                      label: const Text('View Public Storefront'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _openEditDealershipModal(dealer),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit Logo & GST'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text('Showroom Branches', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: () => _openBranchEditor(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Branch'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final b in _branches)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${b.branchName} (${b.city})',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                            if (b.address != null && b.address!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                b.address!,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563)),
                              ),
                            ],
                            if (b.branchPhone != null && b.branchPhone!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Phone: ${b.branchPhone}',
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563)),
                              ),
                            ],
                            if (b.managerName != null && b.managerName!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Manager: ${b.managerName}',
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF1D4ED8)),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _openBranchEditor(existing: b),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => showSellVehicleTypeDialog(
                      context,
                      initialDealerId: dealer.id,
                      initialBranchId: b.id,
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEFF6FF),
                      foregroundColor: const Color(0xFF0038A8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'Post Vehicle',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class DealerStorefrontScreen extends StatefulWidget {
  final int dealerId;
  final String? dealerName;

  const DealerStorefrontScreen({
    super.key,
    required this.dealerId,
    this.dealerName,
  });

  @override
  State<DealerStorefrontScreen> createState() => _DealerStorefrontScreenState();
}

class _DealerStorefrontScreenState extends State<DealerStorefrontScreen> {
  bool _loading = true;
  String? _error;
  DealerProfile? _dealer;
  List<DealerBranch> _branches = [];
  List<UsedVehicleListing> _listings = [];
  int? _selectedBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await UsedMarketplaceService.instance.fetchDealerStorefront(
        widget.dealerId,
        branchId: _selectedBranchId,
      );
      if (mounted) {
        setState(() {
          _dealer = res.dealer;
          _branches = res.branches;
          _listings = res.listings;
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

  String _primaryLocationLabel(UsedVehicleListing item) {
    final loc = (item.locality ?? '').trim();
    if (loc.isNotEmpty) {
      final primary = loc.split(',').first.trim();
      if (primary.isNotEmpty) return primary;
    }
    if ((item.branchName ?? '').trim().isNotEmpty) {
      return item.branchName!.trim();
    }
    return item.branchCity ?? item.city;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0038A8),
        foregroundColor: Colors.white,
        title: Text(
          _dealer?.dealershipName ?? widget.dealerName ?? 'Dealer Storefront',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading storefront...'),
            )
          : _error != null
              ? Center(child: Text(_error!))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_branches.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: const Text('All Branches'),
                                selected: _selectedBranchId == null,
                                onSelected: (_) {
                                  setState(() => _selectedBranchId = null);
                                  _load();
                                },
                              ),
                            ),
                            for (final b in _branches)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('${b.branchName} (${b.city})'),
                                  selected: _selectedBranchId == b.id,
                                  onSelected: (_) {
                                    setState(() => _selectedBranchId = b.id);
                                    _load();
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: _listings.isEmpty
                          ? const Center(child: Text('No active vehicles at this showroom.'))
                          : ListView.builder(
                              padding: const EdgeInsets.all(14),
                              itemCount: _listings.length,
                              itemBuilder: (_, i) {
                                final l = _listings[i];
                                final hasPhotos = l.photoUrls.isNotEmpty;
                                final isGstVerified =
                                    (_dealer?.isGstVerified ?? false) || l.dealerIsGstVerified;
                                final logoUrl = (_dealer?.logoUrl ?? '').isNotEmpty
                                    ? _dealer!.logoUrl
                                    : l.dealerLogoUrl;

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(20),
                                    child: Material(
                                      color: Colors.white,
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => UsedVehicleDetailScreen(
                                                listingId: l.id,
                                                initialListing: l,
                                              ),
                                            ),
                                          );
                                        },
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            SizedBox(
                                              height: 190,
                                              width: double.infinity,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  if (hasPhotos)
                                                    CachedNetworkImage(
                                                      imageUrl: l.photoUrls.first,
                                                      fit: BoxFit.cover,
                                                      memCacheWidth: 720,
                                                      placeholder: (_, _) =>
                                                          Container(color: const Color(0xFFF1F5F9)),
                                                      errorWidget: (_, _, _) => Container(
                                                        color: const Color(0xFFF1F5F9),
                                                        child: const Icon(
                                                          Icons.directions_car,
                                                          size: 48,
                                                          color: Color(0xFF9CA3AF),
                                                        ),
                                                      ),
                                                    )
                                                  else
                                                    Container(
                                                      color: const Color(0xFFF1F5F9),
                                                      child: Icon(
                                                        l.vehicleCategory == 'bike'
                                                            ? Icons.two_wheeler_rounded
                                                            : Icons.directions_car_rounded,
                                                        size: 56,
                                                        color: const Color(0xFF9CA3AF),
                                                      ),
                                                    ),
                                                  if (isGstVerified)
                                                    Positioned(
                                                      bottom: 10,
                                                      left: 10,
                                                      child: Container(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 4,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white.withValues(alpha: 0.95),
                                                          borderRadius: BorderRadius.circular(20),
                                                          boxShadow: const [
                                                            BoxShadow(
                                                              color: Color(0x24000000),
                                                              blurRadius: 6,
                                                              offset: Offset(0, 2),
                                                            ),
                                                          ],
                                                        ),
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            const Icon(
                                                              Icons.verified_rounded,
                                                              color: Color(0xFF16A34A),
                                                              size: 18,
                                                            ),
                                                            const SizedBox(width: 4),
                                                            if ((logoUrl ?? '').isNotEmpty)
                                                              ClipOval(
                                                                child: CachedNetworkImage(
                                                                  imageUrl: logoUrl!,
                                                                  width: 20,
                                                                  height: 20,
                                                                  memCacheWidth: 96,
                                                                  memCacheHeight: 96,
                                                                  fit: BoxFit.cover,
                                                                  errorWidget: (_, _, _) => Container(
                                                                    width: 20,
                                                                    height: 20,
                                                                    decoration: const BoxDecoration(
                                                                      color: Color(0xFFE0E7FF),
                                                                      shape: BoxShape.circle,
                                                                    ),
                                                                    child: const Icon(
                                                                      Icons.storefront_rounded,
                                                                      size: 13,
                                                                      color: Color(0xFF0038A8),
                                                                    ),
                                                                  ),
                                                                ),
                                                              )
                                                            else
                                                              Container(
                                                                width: 20,
                                                                height: 20,
                                                                decoration: const BoxDecoration(
                                                                  color: Color(0xFFE0E7FF),
                                                                  shape: BoxShape.circle,
                                                                ),
                                                                child: const Icon(
                                                                  Icons.storefront_rounded,
                                                                  size: 13,
                                                                  color: Color(0xFF0038A8),
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  if (l.photoUrls.length > 1)
                                                    Positioned(
                                                      bottom: 10,
                                                      right: 10,
                                                      child: Container(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 9,
                                                          vertical: 4,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.black.withValues(alpha: 0.68),
                                                          borderRadius: BorderRadius.circular(99),
                                                        ),
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            const Icon(
                                                              Icons.photo_library_outlined,
                                                              size: 12.5,
                                                              color: Colors.white,
                                                            ),
                                                            const SizedBox(width: 4),
                                                            Text(
                                                              '${l.photoUrls.length} photos',
                                                              style: const TextStyle(
                                                                color: Colors.white,
                                                                fontSize: 11,
                                                                fontWeight: FontWeight.w600,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            Padding(
                                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          '${l.mfgYear} ${l.displayTitle}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 15.5,
                                                            fontWeight: FontWeight.w800,
                                                            color: Color(0xFF111827),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Text(
                                                        formatUsedRupees(l.askingPrice),
                                                        style: const TextStyle(
                                                          fontSize: 15.5,
                                                          fontWeight: FontWeight.w800,
                                                          color: Color(0xFF0038A8),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    '${formatKmDriven(l.kmDriven)} • ${l.fuelType} • ${l.transmission}',
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      color: Color(0xFF6B7280),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.end,
                                                    children: [
                                                      const Icon(
                                                        Icons.location_on_outlined,
                                                        size: 14,
                                                        color: Color(0xFF6B7280),
                                                      ),
                                                      const SizedBox(width: 2),
                                                      Flexible(
                                                        child: Text(
                                                          _primaryLocationLabel(l),
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 12,
                                                            color: Color(0xFF6B7280),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}
