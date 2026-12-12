import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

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

  Future<void> _registerDealership() async {
    if (!_regFormKey.currentState!.validate()) return;
    setState(() => _registering = true);
    try {
      await UsedMarketplaceService.instance.registerDealership({
        'dealership_name': _dealerNameCtrl.text.trim(),
        if (_gstinCtrl.text.trim().isNotEmpty) 'gstin': _gstinCtrl.text.trim(),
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
          TextFormField(
            controller: _dealerNameCtrl,
            decoration: const InputDecoration(labelText: 'Dealership Name *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _gstinCtrl,
            decoration: const InputDecoration(labelText: 'GSTIN (Optional)', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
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
                    Expanded(
                      child: Text(
                        dealer.dealershipName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (dealer.isVerified)
                      const Chip(
                        label: Text('Verified Dealer', style: TextStyle(fontSize: 11.5, color: Color(0xFF1D4ED8))),
                        backgroundColor: Color(0xFFEFF6FF),
                      ),
                  ],
                ),
                if (dealer.gstin != null && dealer.gstin!.isNotEmpty)
                  Text('GSTIN: ${dealer.gstin}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
                const SizedBox(height: 8),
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
