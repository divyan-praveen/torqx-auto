import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../services/active_visits_service.dart';
import '../services/auth_service.dart';
import '../services/my_garage_service.dart';

class QrCustomerCheckinScreen extends StatefulWidget {
  const QrCustomerCheckinScreen({super.key, required this.garageId});

  final int garageId;

  @override
  State<QrCustomerCheckinScreen> createState() =>
      _QrCustomerCheckinScreenState();
}

class _QrCustomerCheckinScreenState extends State<QrCustomerCheckinScreen> {
  static const Color _navy = Color(0xFF0038A8);
  static const Color _bg = Color(0xFFF2F3F5);

  final _plateController = TextEditingController();
  final _phoneController = TextEditingController();
  final _nameController = TextEditingController();
  final _odometerController = TextEditingController();
  final _issueController = TextEditingController();

  bool _isLoadingGarage = true;
  bool _isSubmitting = false;
  bool _submitted = false;
  String? _errorMessage;

  bool _isLookingUpVehicle = false;
  Map<String, String>? _resolvedVehicle;
  String? _lookupMessage;
  bool _lookupIsError = false;

  String _garageName = 'TorQx Garage';
  bool _hideOdometer = false;
  List<String> _services = const [];
  final Set<String> _selectedServices = {};

  List<GarageVehicle> _savedVehicles = const [];
  GarageVehicle? _selectedSavedVehicle;

  String? _submittedPlate;
  List<String> _submittedServices = const [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _plateController.dispose();
    _phoneController.dispose();
    _nameController.dispose();
    _odometerController.dispose();
    _issueController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    await Future.wait([
      _fetchGarageDetails(),
      _prefillUserAndVehicles(),
    ]);
    if (mounted) {
      setState(() => _isLoadingGarage = false);
    }
  }

  Future<void> _fetchGarageDetails() async {
    try {
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/public/checkin/${widget.garageId}'),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['success'] == true) {
          final garage = data['garage'];
          if (garage is Map) {
            _garageName =
                (garage['garage_name'] ?? 'TorQx Garage').toString();
            _hideOdometer = garage['hide_odometer'] == true;
          }
          if (data['services'] is List) {
            _services = (data['services'] as List)
                .map((e) => e is Map
                    ? (e['name'] ?? '').toString().trim()
                    : e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList();
          }
        }
      }
    } catch (_) {
      // Keep clean fallback check-in form even if garage metadata fails
    }
  }

  Future<void> _prefillUserAndVehicles() async {
    final user = AuthService.instance.currentUserNotifier.value;
    if (user != null) {
      final phoneDigits = (user.phone ?? '').replaceAll(RegExp(r'\D'), '');
      if (phoneDigits.length >= 10 && _phoneController.text.trim().isEmpty) {
        _phoneController.text =
            phoneDigits.substring(phoneDigits.length - 10);
      }
      if (user.fullName.trim().isNotEmpty &&
          _nameController.text.trim().isEmpty) {
        _nameController.text = user.fullName.trim();
      }
      final vehicles = await MyGarageService.instance.getVehicles();
      if (mounted) {
        setState(() {
          _savedVehicles = vehicles;
          if (vehicles.isNotEmpty && _selectedSavedVehicle == null) {
            _selectedSavedVehicle = vehicles.firstWhere(
              (v) => v.isDefault,
              orElse: () => vehicles.first,
            );
          }
        });
      }
    }
  }

  Future<void> _handleSignInTap() async {
    final ok = await AuthService.instance.ensureSignedIn(context);
    if (ok && mounted) {
      await _prefillUserAndVehicles();
      setState(() {});
    }
  }

  String _sanitizePlate(String raw) {
    return raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  Future<void> _lookupVehicle() async {
    final cleanPlate = _plateController.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleanPlate.length < 6) {
      setState(() {
        _resolvedVehicle = null;
        _lookupMessage = 'Enter a valid registration number';
        _lookupIsError = true;
      });
      return;
    }

    setState(() {
      _isLookingUpVehicle = true;
      _lookupMessage = null;
      _lookupIsError = false;
    });

    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/vehicle/$cleanPlate'))
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['success'] == true && data['vehicle'] is Map) {
          final v = Map<String, dynamic>.from(data['vehicle'] as Map);
          final make = (v['make'] ?? '').toString().trim();
          final model = (v['model'] ?? '').toString().trim();
          if (make.isNotEmpty || model.isNotEmpty) {
            setState(() {
              _isLookingUpVehicle = false;
              _resolvedVehicle = {
                'make': make,
                'model': model,
                'fuel_type': (v['fuel_type'] ?? '').toString().trim(),
                'year': (v['year'] ?? v['mfg_year'] ?? '').toString().trim(),
                'vehicle_type': (v['vehicle_type'] ?? '').toString().trim(),
                'color': (v['color'] ?? '').toString().trim(),
              };
              _lookupMessage = null;
              _lookupIsError = false;
            });
            return;
          }
        }
      }

      setState(() {
        _isLookingUpVehicle = false;
        _resolvedVehicle = null;
        _lookupMessage =
            'Details not found — you can still continue check-in.';
        _lookupIsError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLookingUpVehicle = false;
        _resolvedVehicle = null;
        _lookupMessage =
            'Details not found — you can still continue check-in.';
        _lookupIsError = false;
      });
    }
  }

  Future<void> _submitCheckin() async {
    FocusScope.of(context).unfocus();
    final plate = _sanitizePlate(_plateController.text);
    _plateController.text = plate;

    if (plate.length < 4) {
      setState(() {
        _errorMessage = 'Please enter a valid vehicle registration number.';
      });
      return;
    }

    String phoneDigits =
        _phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (phoneDigits.length == 12 && phoneDigits.startsWith('91')) {
      phoneDigits = phoneDigits.substring(2);
    }
    if (!RegExp(r'^\d{10}$').hasMatch(phoneDigits)) {
      setState(() {
        _errorMessage = 'Please enter a valid 10-digit mobile number.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final token = await AuthService.instance.getToken();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      final v = _selectedSavedVehicle;
      final rv = _resolvedVehicle;
      final resolvedMake = (rv?['make'] ?? '').isNotEmpty
          ? rv!['make']!
          : (v != null ? v.brand.trim() : '');
      final resolvedModel = (rv?['model'] ?? '').isNotEmpty
          ? rv!['model']!
          : (v != null ? v.modelName.trim() : '');
      final resolvedFuel = (rv?['fuel_type'] ?? '').isNotEmpty
          ? rv!['fuel_type']!
          : (v != null ? v.fuelType.trim() : '');
      final resolvedYear = (rv?['year'] ?? '').isNotEmpty ? rv!['year']! : '';
      final resolvedType = (rv?['vehicle_type'] ?? '').isNotEmpty
          ? rv!['vehicle_type']!
          : (v != null ? v.vehicleCategory.trim() : '');
      final resolvedColor =
          (rv?['color'] ?? '').isNotEmpty ? rv!['color']! : '';

      final payload = <String, dynamic>{
        'vehicle_number': plate,
        if (resolvedMake.isNotEmpty) 'make': resolvedMake,
        if (resolvedModel.isNotEmpty) 'model': resolvedModel,
        if (resolvedFuel.isNotEmpty) 'fuel_type': resolvedFuel,
        if (resolvedYear.isNotEmpty) 'year': resolvedYear,
        if (resolvedType.isNotEmpty) 'vehicle_type': resolvedType,
        if (resolvedColor.isNotEmpty) 'color': resolvedColor,
        if (!_hideOdometer && _odometerController.text.trim().isNotEmpty)
          'odometer_km': _odometerController.text.trim(),
        'customer_name': _nameController.text.trim(),
        'customer_phone': phoneDigits,
        'selected_services': _selectedServices.toList(),
        'issue_notes': _issueController.text.trim(),
      };

      final res = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/checkins/${widget.garageId}/submit'),
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(res.body);
      if ((res.statusCode == 200 || res.statusCode == 201) &&
          data is Map &&
          data['success'] == true) {
        ActiveVisitsService.instance.notifyChanged();
        if (mounted) {
          setState(() {
            _isSubmitting = false;
            _submitted = true;
            _submittedPlate =
                (data['vehicle_number'] ?? plate).toString().toUpperCase();
            _submittedServices = _selectedServices.toList();
          });
        }
        return;
      }

      final msg = (data is Map && data['message'] != null)
          ? data['message'].toString()
          : 'Could not submit check-in. Please try again.';
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = msg;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'Network error. Please check your connection.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AuthUser?>(
      valueListenable: AuthService.instance.currentUserNotifier,
      builder: (context, user, _) {
        return Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            title: Text(
              _garageName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: _isLoadingGarage
              ? const Center(
                  child: CircularProgressIndicator(color: _navy),
                )
              : _submitted
                  ? _buildConfirmationView(isLoggedIn: user != null)
                  : _buildFormView(user: user),
        );
      },
    );
  }

  Widget _buildResolvedVehiclePreview(Map<String, String> rv) {
    final isTwoWheeler =
        (rv['vehicle_type'] ?? '').toLowerCase().contains('2');
    final title = [rv['make'] ?? '', rv['model'] ?? '']
        .where((e) => e.isNotEmpty)
        .join(' ');
    final subtitle = [
      rv['year'] ?? '',
      rv['fuel_type'] ?? '',
      rv['vehicle_type'] ?? '',
      rv['color'] ?? '',
    ].where((e) => e.isNotEmpty).join(' • ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFD1FAE5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isTwoWheeler
                  ? Icons.two_wheeler_rounded
                  : Icons.directions_car_rounded,
              color: const Color(0xFF047857),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF065F46),
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmationView({required bool isLoggedIn}) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Color(0xFFECFDF5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF059669),
                  size: 38,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Check-In Confirmed!',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _submittedPlate ?? '',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: _navy,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Your vehicle is registered at $_garageName. Our advisor will confirm details shortly.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              if (_submittedServices.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: _submittedServices
                      .map(
                        (s) => Chip(
                          label: Text(
                            s,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          backgroundColor: const Color(0xFFF3F4F6),
                          side: BorderSide.none,
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    ActiveVisitsService.instance.notifyChanged();
                    Navigator.of(context).pop(true);
                  },
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(
                    isLoggedIn ? 'View Live Status' : 'Back to Home',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormView({required AuthUser? user}) {
    final isLoggedIn = user != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isLoggedIn) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFDBEAFE)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0D0038A8),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.track_changes_rounded,
                      color: _navy,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sign in to track live status & bill',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Or continue as guest below',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _handleSignInTap,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'Sign In / Register',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLoggedIn ? 'Quick Garage Check-In' : 'Continue as Guest',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Enter your vehicle and contact details to check in.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6B7280),
                  ),
                ),
                if (isLoggedIn && _savedVehicles.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'My Garage Vehicle (Optional)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _savedVehicles.map((v) {
                      final selected = _selectedSavedVehicle?.id == v.id;
                      return ChoiceChip(
                        label: Text(v.displayTitle),
                        selected: selected,
                        selectedColor: const Color(0xFFEFF6FF),
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? _navy : const Color(0xFF374151),
                        ),
                        onSelected: (val) {
                          setState(() {
                            _selectedSavedVehicle = val ? v : null;
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _plateController,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[a-zA-Z0-9]'),
                          ),
                          LengthLimitingTextInputFormatter(16),
                        ],
                        onChanged: (_) {
                          if (_resolvedVehicle != null ||
                              _lookupMessage != null) {
                            setState(() {
                              _resolvedVehicle = null;
                              _lookupMessage = null;
                              _lookupIsError = false;
                            });
                          }
                        },
                        decoration: const InputDecoration(
                          labelText: 'Vehicle Registration Number *',
                          hintText: 'e.g. KA01AB1234',
                          prefixIcon: Icon(Icons.directions_car_outlined),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 56,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed:
                            _isLookingUpVehicle ? null : _lookupVehicle,
                        child: _isLookingUpVehicle
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Search',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                      ),
                    ),
                  ],
                ),
                if (_lookupMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _lookupMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _lookupIsError
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
                if (_resolvedVehicle != null) ...[
                  const SizedBox(height: 10),
                  _buildResolvedVehiclePreview(_resolvedVehicle!),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Mobile Number (+91) *',
                    hintText: '10-digit mobile number',
                    prefixText: '+91 ',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Your Name (Optional)',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                if (!_hideOdometer) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _odometerController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Odometer Reading (KM) - Optional',
                      hintText: 'e.g. 24500',
                      prefixIcon: Icon(Icons.speed_outlined),
                    ),
                  ),
                ],
                if (_services.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'Select Services',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _services.map((svc) {
                      final active = _selectedServices.contains(svc);
                      return FilterChip(
                        label: Text(svc),
                        selected: active,
                        selectedColor: const Color(0xFFEFF6FF),
                        checkmarkColor: _navy,
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: active ? _navy : const Color(0xFF374151),
                        ),
                        onSelected: (val) {
                          setState(() {
                            if (val) {
                              _selectedServices.add(svc);
                            } else {
                              _selectedServices.remove(svc);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _issueController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Describe Your Issue (Optional)',
                    hintText: 'Any noise, warning light, or specific request...',
                    alignLabelWithHint: true,
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitCheckin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Submit Check-In',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
