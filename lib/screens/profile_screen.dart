import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';
import '../theme/torqx_colors.dart';
import '../widgets/location_picker_map_sheet.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'dealer_portal_screen.dart';
import 'my_used_listings_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();

  AuthUser? _user;
  bool _loading = true;
  bool _saving = false;
  bool _uploadingAvatar = false;
  bool _detectingCity = false;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = await AuthService.instance.getUser();
    final cachedCity = await AuthService.instance.getCachedCity();
    if (!mounted) return;
    setState(() {
      _user = user;
      _nameCtrl.text = user?.fullName ?? '';
      _phoneCtrl.text = user?.phone ?? '';
      final savedCity = (user?.city ?? '').trim();
      _cityCtrl.text = savedCity.isNotEmpty ? savedCity : (cachedCity ?? '');
      _loading = false;
    });

    final refreshed = await AuthService.instance.fetchProfile() ??
        await AuthService.instance.refreshMe();
    if (mounted && refreshed != null) {
      setState(() {
        _user = refreshed;
        if (_nameCtrl.text.trim().isEmpty) _nameCtrl.text = refreshed.fullName;
        if (_phoneCtrl.text.trim().isEmpty) _phoneCtrl.text = refreshed.phone ?? '';
        if (_cityCtrl.text.trim().isEmpty) _cityCtrl.text = refreshed.city ?? '';
      });
    }
  }

  Future<void> _pickAndUploadAvatar(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() => _uploadingAvatar = true);
      final bytes = await picked.readAsBytes();
      await AuthService.instance.uploadAvatar(bytes, picked.name);
      final updated = await AuthService.instance.getUser();
      if (!mounted) return;
      setState(() => _user = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _removeAvatar() async {
    setState(() => _uploadingAvatar = true);
    try {
      await AuthService.instance.removeAvatar();
      final updated = await AuthService.instance.getUser();
      if (!mounted) return;
      setState(() => _user = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo removed.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  void _showAvatarPickerSheet() {
    if (_uploadingAvatar) return;
    final hasAvatar = (_user?.avatarUrl ?? '').isNotEmpty;
    showModalBottomSheet<void>(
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
                'Profile Photo (Optional)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined, color: TorqxColors.primary),
                title: const Text('Take Photo (Camera)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadAvatar(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: TorqxColors.primary),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadAvatar(ImageSource.gallery);
                },
              ),
              if (hasAvatar)
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                  title: const Text(
                    'Remove Photo',
                    style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _removeAvatar();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _detectCityFromGps({bool silent = false}) async {
    if (_detectingCity) return;
    setState(() => _detectingCity = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enable device GPS to detect city.')),
          );
        }
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location permission denied.')),
          );
        }
        return;
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) return;

      final geo = await LocationPickerMapSheet.reverseGeocode(
        pos.latitude,
        pos.longitude,
      );
      if (!mounted) return;
      if (geo.city.isNotEmpty) {
        setState(() => _cityCtrl.text = geo.city);
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not resolve city name from GPS.')),
        );
      }
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to detect current city.')),
        );
      }
    } finally {
      if (mounted) setState(() => _detectingCity = false);
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    final rawPhone = _phoneCtrl.text.trim();
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (rawPhone.isNotEmpty && digits.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid 10-digit mobile number.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final updated = await AuthService.instance.updateProfile(
        fullName: _nameCtrl.text.trim(),
        phone: digits,
        city: _cityCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _user = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated successfully!')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.w800)),
        content: const Text('Are you sure you want to sign out of TorqX Auto?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await AuthService.instance.signOut();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final initial = (user?.fullName.trim().isNotEmpty ?? false)
        ? user!.fullName.trim()[0].toUpperCase()
        : 'U';

    return Scaffold(
      backgroundColor: const Color(0xFFF2F3F5),
      appBar: AppBar(
        title: const Text('My Profile'),
      ),
      body: _loading
          ? const Center(
              child: TorqxMuscleCarLoader(message: 'Loading profile...'),
            )
          : user == null
              ? const Center(child: Text('Not signed in.'))
              : Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    child: Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            children: [
                              GestureDetector(
                                onTap: _showAvatarPickerSheet,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    CircleAvatar(
                                      radius: 34,
                                      backgroundColor: TorqxColors.primaryTint,
                                      child: _uploadingAvatar
                                          ? const SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(strokeWidth: 2.5),
                                            )
                                          : (user.avatarUrl ?? '').isNotEmpty
                                              ? ClipOval(
                                                  child: CachedNetworkImage(
                                                    imageUrl: user.avatarUrl!,
                                                    width: 68,
                                                    height: 68,
                                                    fit: BoxFit.cover,
                                                    errorWidget: (_, _, _) => Text(
                                                      initial,
                                                      style: const TextStyle(
                                                        color: TorqxColors.primary,
                                                        fontWeight: FontWeight.w800,
                                                        fontSize: 26,
                                                      ),
                                                    ),
                                                  ),
                                                )
                                              : Text(
                                                  initial,
                                                  style: const TextStyle(
                                                    color: TorqxColors.primary,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 26,
                                                  ),
                                                ),
                                    ),
                                    Positioned(
                                      right: -2,
                                      bottom: -2,
                                      child: Container(
                                        padding: const EdgeInsets.all(5),
                                        decoration: BoxDecoration(
                                          color: TorqxColors.primary,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 2),
                                        ),
                                        child: const Icon(
                                          Icons.camera_alt_rounded,
                                          size: 13,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                user.fullName,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF111827),
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  user.email,
                                  if ((user.phone ?? '').trim().isNotEmpty) '+91 ${user.phone}',
                                ].join(' • '),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF6B7280),
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'TorqX Auto Member',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF0038A8),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'ACCOUNT DETAILS',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: Color(0xFF6B7280),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _nameCtrl,
                                textCapitalization: TextCapitalization.words,
                                decoration: _softProfileDecoration(
                                  label: 'Full Name',
                                  prefixIcon: const Icon(Icons.person_outline_rounded),
                                ),
                                validator: (v) => (v == null || v.trim().isEmpty)
                                    ? 'Full Name is required'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _phoneCtrl,
                                keyboardType: TextInputType.phone,
                                maxLength: 10,
                                decoration: _softProfileDecoration(
                                  label: 'Mobile Number',
                                  prefixText: '+91 ',
                                  prefixIcon: const Icon(Icons.phone_outlined),
                                ).copyWith(counterText: ''),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                initialValue: user.email,
                                readOnly: true,
                                decoration: _softProfileDecoration(
                                  label: 'Email Address',
                                  prefixIcon: const Icon(Icons.email_outlined),
                                ),
                                style: const TextStyle(color: Color(0xFF6B7280)),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _cityCtrl,
                                textCapitalization: TextCapitalization.words,
                                decoration: _softProfileDecoration(
                                  label: 'City',
                                  prefixIcon: const Icon(Icons.location_city_outlined),
                                  suffixIcon: IconButton(
                                    onPressed:
                                        _detectingCity ? null : () => _detectCityFromGps(),
                                    tooltip: 'Detect current city',
                                    icon: _detectingCity
                                        ? const TorqxMuscleCarLoader(
                                            compact: true,
                                            height: 22,
                                          )
                                        : const Icon(
                                            Icons.my_location_rounded,
                                            color: TorqxColors.primary,
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                height: 50,
                                child: FilledButton(
                                  onPressed: _saving ? null : _saveProfile,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF0038A8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: _saving
                                      ? const TorqxMuscleCarLoader(
                                          compact: true,
                                          height: 26,
                                        )
                                      : const Text(
                                          'Save Changes',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: const Icon(
                                  Icons.inventory_2_outlined,
                                  color: TorqxColors.primary,
                                ),
                                title: const Text(
                                  'My Used Car/Bike Listings',
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const MyUsedListingsScreen(),
                                  ),
                                ),
                              ),
                              const Divider(height: 1),
                              ListTile(
                                leading: const Icon(
                                  Icons.storefront_outlined,
                                  color: TorqxColors.primary,
                                ),
                                title: const Text(
                                  'Dealer & Branch Portal',
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const DealerPortalScreen(),
                                    ),
                                  );
                                  _loadProfile();
                                },
                              ),
                              const Divider(height: 1),
                              ListTile(
                                leading: const Icon(
                                  Icons.logout_rounded,
                                  color: Color(0xFFE11D48),
                                ),
                                title: const Text(
                                  'Sign Out',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Color(0xFFE11D48),
                                  ),
                                ),
                                onTap: _confirmSignOut,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }

  InputDecoration _softProfileDecoration({
    required String label,
    Widget? prefixIcon,
    String? prefixText,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixText: prefixText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.5),
      ),
    );
  }
}
