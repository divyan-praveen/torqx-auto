import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/used_marketplace_models.dart';
import '../services/used_marketplace_service.dart';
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
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _showBranchPhone = true;
  bool _registering = false;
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
    _load();
  }

  @override
  void dispose() {
    _dealerNameCtrl.dispose();
    _gstinCtrl.dispose();
    _branchNameCtrl.dispose();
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

  Future<void> _registerDealership() async {
    if (!_regFormKey.currentState!.validate()) return;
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
        'city': _cityCtrl.text.trim(),
        if (_stateCtrl.text.trim().isNotEmpty) 'state': _stateCtrl.text.trim(),
        if (_addressCtrl.text.trim().isNotEmpty) 'address': _addressCtrl.text.trim(),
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
    final nameCtrl = TextEditingController(text: existing?.branchName ?? '');
    final cityCtrl = TextEditingController(text: existing?.city ?? '');
    final stateCtrl = TextEditingController(text: existing?.state ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final phoneCtrl = TextEditingController(text: existing?.branchPhone ?? '');
    final mgrCtrl = TextEditingController(
      text: existing?.managerPhone ?? existing?.managerEmail ?? '',
    );
    bool showPhone = existing?.showBranchPhone ?? true;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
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
                  decoration: const InputDecoration(labelText: 'Branch Name *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: cityCtrl,
                        decoration: const InputDecoration(labelText: 'City *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: stateCtrl,
                        decoration: const InputDecoration(labelText: 'State', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addrCtrl,
                  decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Branch Phone', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mgrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Assign Branch Manager (Phone or Email)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show Branch Phone to Buyers'),
                  value: showPhone,
                  onChanged: (v) => setModalState(() => showPhone = v),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty || cityCtrl.text.trim().isEmpty) {
                      return;
                    }
                    try {
                      await UsedMarketplaceService.instance.saveBranch(
                        branchId: existing?.id,
                        payload: {
                          'branch_name': nameCtrl.text.trim(),
                          'city': cityCtrl.text.trim(),
                          'state': stateCtrl.text.trim(),
                          'address': addrCtrl.text.trim(),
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
        ),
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
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _cityCtrl,
                  decoration: const InputDecoration(labelText: 'City *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _stateCtrl,
                  decoration: const InputDecoration(labelText: 'State', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _addressCtrl,
            decoration: const InputDecoration(labelText: 'Branch Address', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Branch Phone', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show Branch Phone to Logged-In Buyers'),
            value: _showBranchPhone,
            onChanged: (v) => setState(() => _showBranchPhone = v),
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
            child: ListTile(
              title: Text('${b.branchName} (${b.city})', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (b.address != null && b.address!.isNotEmpty) Text(b.address!),
                  if (b.branchPhone != null && b.branchPhone!.isNotEmpty) Text('Phone: ${b.branchPhone}'),
                  if (b.managerName != null && b.managerName!.isNotEmpty)
                    Text('Manager: ${b.managerName}', style: const TextStyle(color: Color(0xFF1D4ED8))),
                ],
              ),
              trailing: IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openBranchEditor(existing: b),
              ),
            ),
          ),
      ],
    );
  }
}

class DealerStorefrontScreen extends StatefulWidget {
  final int dealerId;

  const DealerStorefrontScreen({super.key, required this.dealerId});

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_dealer?.dealershipName ?? 'Dealer Storefront', style: const TextStyle(fontWeight: FontWeight.w800)),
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
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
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
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  color: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  child: ListTile(
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => UsedVehicleDetailScreen(listingId: l.id),
                                        ),
                                      );
                                    },
                                    leading: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: l.photoUrls.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: l.photoUrls.first,
                                              width: 64,
                                              height: 54,
                                              fit: BoxFit.cover,
                                            )
                                          : Container(
                                              width: 64,
                                              height: 54,
                                              color: const Color(0xFFE5E7EB),
                                              child: const Icon(Icons.directions_car),
                                            ),
                                    ),
                                    title: Text('${l.mfgYear} ${l.displayTitle}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Text('${formatKmDriven(l.kmDriven)} • ${l.fuelType} • ${l.branchCity ?? l.city}'),
                                    trailing: Text(
                                      formatUsedRupees(l.askingPrice),
                                      style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0038A8)),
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
