import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/used_marketplace_models.dart';
import '../services/auth_service.dart';
import '../services/used_marketplace_service.dart';
import 'dealer_portal_screen.dart';
import 'my_used_listings_screen.dart';

class SellUsedVehicleScreen extends StatefulWidget {
  final String initialCategory;

  const SellUsedVehicleScreen({super.key, this.initialCategory = 'car'});

  @override
  State<SellUsedVehicleScreen> createState() => _SellUsedVehicleScreenState();
}

class _SellUsedVehicleScreenState extends State<SellUsedVehicleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  // Dealership state
  DealerProfile? _dealer;
  List<DealerBranch> _allBranches = [];
  bool _postAsDealer = false;
  int? _selectedBranchId;

  // Vehicle fields
  late String _category;
  final _plateCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _variantCtrl = TextEditingController();
  final _yearCtrl = TextEditingController(text: '2021');
  String _fuelType = 'Petrol';
  String _transmission = 'Manual';
  final _kmCtrl = TextEditingController();
  int _ownerNumber = 1;
  final _colorCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _cityCtrl = TextEditingController(text: 'Bengaluru');
  final _localityCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _allowPhoneView = false;

  final List<File> _pickedPhotos = [];
  bool _lookingUpPlate = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory == 'bike' ? 'bike' : 'car';
    _loadDealershipAndUser();
  }

  @override
  void dispose() {
    _plateCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _variantCtrl.dispose();
    _yearCtrl.dispose();
    _kmCtrl.dispose();
    _colorCtrl.dispose();
    _priceCtrl.dispose();
    _cityCtrl.dispose();
    _localityCtrl.dispose();
    _descCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDealershipAndUser() async {
    try {
      final user = await AuthService.instance.getUser();
      if (user?.phone != null && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = user!.phone!;
      }
      final res = await UsedMarketplaceService.instance.fetchMyDealership();
      final combined = [...res.branches, ...res.managedBranches];
      if (mounted) {
        setState(() {
          _dealer = res.dealer;
          _allBranches = combined;
          if (combined.isNotEmpty) {
            _selectedBranchId = combined.first.id;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _autoFillFromPlate() async {
    final plate = _plateCtrl.text.trim();
    if (plate.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid registration number (e.g. KA04MN1254)')),
      );
      return;
    }
    setState(() => _lookingUpPlate = true);
    try {
      final v = await UsedMarketplaceService.instance.lookupVehiclePlate(plate);
      if (!mounted) return;
      if (v == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plate details not found — please fill manually.')),
        );
      } else {
        setState(() {
          if ((v['make'] ?? '').toString().isNotEmpty) _brandCtrl.text = v['make'].toString();
          if ((v['model'] ?? '').toString().isNotEmpty) _modelCtrl.text = v['model'].toString();
          if ((v['year'] ?? '').toString().isNotEmpty) _yearCtrl.text = v['year'].toString();
          if ((v['color'] ?? '').toString().isNotEmpty) _colorCtrl.text = v['color'].toString();
          final fuel = (v['fuel_type'] ?? '').toString();
          if (['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid'].contains(fuel)) {
            _fuelType = fuel;
          }
          final vType = (v['vehicle_type'] ?? '').toString().toLowerCase();
          if (vType.contains('2') || vType.contains('bike') || vType.contains('scooter')) {
            _category = 'bike';
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vehicle details auto-filled!')),
        );
      }
    } finally {
      if (mounted) setState(() => _lookingUpPlate = false);
    }
  }

  Future<void> _pickImages() async {
    final remaining = 8 - _pickedPhotos.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum 8 photos allowed.')),
      );
      return;
    }
    final picked = await _picker.pickMultiImage(
      maxWidth: 1280,
      imageQuality: 82,
    );
    if (picked.isNotEmpty && mounted) {
      setState(() {
        _pickedPhotos.addAll(picked.take(remaining).map((x) => File(x.path)));
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_pickedPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least 1 photo of your vehicle.')),
      );
      return;
    }
    if (_postAsDealer && _selectedBranchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a showroom branch.')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final urls = await UsedMarketplaceService.instance.uploadPhotos(_pickedPhotos);
      await UsedMarketplaceService.instance.createListing({
        'seller_type': _postAsDealer ? 'dealer' : 'individual',
        if (_postAsDealer) 'branch_id': _selectedBranchId,
        'vehicle_category': _category,
        'brand': _brandCtrl.text.trim(),
        'model_name': _modelCtrl.text.trim(),
        if (_variantCtrl.text.trim().isNotEmpty) 'variant_name': _variantCtrl.text.trim(),
        'mfg_year': int.parse(_yearCtrl.text.trim()),
        'fuel_type': _fuelType,
        'transmission': _transmission,
        'km_driven': int.parse(_kmCtrl.text.trim()),
        'owner_number': _ownerNumber,
        if (_colorCtrl.text.trim().isNotEmpty) 'color': _colorCtrl.text.trim(),
        'asking_price': int.parse(_priceCtrl.text.trim()),
        if (_plateCtrl.text.trim().isNotEmpty) 'registration_number': _plateCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        if (_localityCtrl.text.trim().isNotEmpty) 'locality': _localityCtrl.text.trim(),
        if (_descCtrl.text.trim().isNotEmpty) 'description': _descCtrl.text.trim(),
        'photo_urls': urls,
        'show_phone_to_logged_in': _allowPhoneView,
        if (_phoneCtrl.text.trim().isNotEmpty) 'contact_phone': _phoneCtrl.text.trim(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vehicle published for 30 days!')),
      );
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MyUsedListingsScreen()),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDealerAccess = _dealer != null || _allBranches.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sell Car / Bike', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (hasDealerAccess) ...[
              Card(
                color: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Posting As', style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      SegmentedButton<bool>(
                        segments: [
                          const ButtonSegment(value: false, label: Text('Personal Owner')),
                          ButtonSegment(
                            value: true,
                            label: Text(_dealer?.dealershipName ?? 'Dealership'),
                          ),
                        ],
                        selected: {_postAsDealer},
                        onSelectionChanged: (s) => setState(() => _postAsDealer = s.first),
                      ),
                      if (_postAsDealer && _allBranches.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          initialValue: _selectedBranchId,
                          decoration: const InputDecoration(
                            labelText: 'Select Showroom Branch',
                            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                          ),
                          items: _allBranches
                              .map(
                                (b) => DropdownMenuItem(
                                  value: b.id,
                                  child: Text('${b.branchName} (${b.city})'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _selectedBranchId = v),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              InkWell(
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DealerPortalScreen()),
                  );
                  _loadDealershipAndUser();
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.storefront_rounded, color: Color(0xFF1D4ED8)),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Are you a Used Car/Bike Dealer? Register your Dealership & Branches (Free) ›',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF1E40AF)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Step 1: Category & Registration Number
            const Text('1. Vehicle Type & Plate', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'car', icon: Icon(Icons.directions_car), label: Text('Car')),
                ButtonSegment(value: 'bike', icon: Icon(Icons.two_wheeler), label: Text('Bike')),
              ],
              selected: {_category},
              onSelectionChanged: (s) => setState(() => _category = s.first),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Registration Number (Optional)',
                      hintText: 'e.g. KA04MN1254',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _lookingUpPlate ? null : _autoFillFromPlate,
                  child: _lookingUpPlate
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Auto-Fill\nDetails', textAlign: TextAlign.center),
                ),
              ],
            ),

            const SizedBox(height: 16),
            const Text('2. Vehicle Specs', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _brandCtrl,
                    decoration: const InputDecoration(labelText: 'Brand *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _modelCtrl,
                    decoration: const InputDecoration(labelText: 'Model *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _variantCtrl,
                    decoration: const InputDecoration(labelText: 'Variant (Optional)', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _yearCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Mfg Year *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    validator: (v) => (int.tryParse(v ?? '') == null) ? 'Valid year' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _fuelType,
                    decoration: const InputDecoration(labelText: 'Fuel', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    items: const ['Petrol', 'Diesel', 'CNG', 'Electric', 'Hybrid']
                        .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                        .toList(),
                    onChanged: (v) => setState(() => _fuelType = v ?? 'Petrol'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _transmission,
                    decoration: const InputDecoration(labelText: 'Transmission', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    items: const ['Manual', 'Automatic']
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (v) => setState(() => _transmission = v ?? 'Manual'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _kmCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'KM Driven *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    validator: (v) => (int.tryParse(v ?? '') == null) ? 'Valid KM' : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _ownerNumber,
                    decoration: const InputDecoration(labelText: 'Owner', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                    items: const [
                      DropdownMenuItem(value: 1, child: Text('1st Owner')),
                      DropdownMenuItem(value: 2, child: Text('2nd Owner')),
                      DropdownMenuItem(value: 3, child: Text('3rd Owner')),
                      DropdownMenuItem(value: 4, child: Text('4th+ Owner')),
                    ],
                    onChanged: (v) => setState(() => _ownerNumber = v ?? 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _colorCtrl,
              decoration: const InputDecoration(labelText: 'Color (Optional)', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
            ),

            const SizedBox(height: 16),
            const Text('3. Photos (1 to 8)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < _pickedPhotos.length; i++)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(_pickedPhotos[i], width: 84, height: 84, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: GestureDetector(
                          onTap: () => setState(() => _pickedPhotos.removeAt(i)),
                          child: const CircleAvatar(
                            radius: 11,
                            backgroundColor: Colors.black87,
                            child: Icon(Icons.close, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_pickedPhotos.length < 8)
                  InkWell(
                    onTap: _pickImages,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFD1D5DB)),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined, color: Color(0xFF0038A8)),
                          SizedBox(height: 4),
                          Text('Add', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 16),
            const Text('4. Price, Location & Privacy', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            TextFormField(
              controller: _priceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Asking Price (₹) *', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
              validator: (v) => (int.tryParse(v ?? '') == null) ? 'Valid price required' : null,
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
                    controller: _localityCtrl,
                    decoration: const InputDecoration(labelText: 'Locality (Optional)', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _descCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Description (Service history, accessories, condition)',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
              ),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Allow logged-in buyers to view my phone number',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Off by default: Chat Only (Keep my phone number private until I share it in chat)',
                style: TextStyle(fontSize: 12),
              ),
              value: _allowPhoneView,
              onChanged: (v) => setState(() => _allowPhoneView = v),
            ),
            if (_allowPhoneView) ...[
              const SizedBox(height: 6),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Contact Phone Number',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0038A8),
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              child: _submitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Publish Listing (30 Days Free)', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
