import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../widgets/location_picker_map_sheet.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'local_api_cache_service.dart';
import 'my_garage_service.dart';
import 'on_road_price_service.dart';
import 'push_notification_service.dart';
import 'saved_places_service.dart';
import 'used_marketplace_service.dart';

class AuthUser {
  final int id;
  final String fullName;
  final String email;
  final String? phone;
  final String? city;
  final String? avatarUrl;
  final String role;

  const AuthUser({
    required this.id,
    required this.fullName,
    required this.email,
    this.phone,
    this.city,
    this.avatarUrl,
    this.role = 'customer',
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      fullName: (json['full_name'] ?? json['fullName'] ?? 'TorqX User').toString(),
      email: (json['email'] ?? '').toString(),
      phone: json['phone']?.toString(),
      city: json['city']?.toString(),
      avatarUrl: json['avatar_url']?.toString(),
      role: (json['role'] ?? 'customer').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'email': email,
        'phone': phone,
        'city': city,
        'avatar_url': avatarUrl,
        'role': role,
      };

  AuthUser copyWith({
    String? fullName,
    String? phone,
    String? city,
    String? avatarUrl,
    bool clearAvatar = false,
  }) {
    return AuthUser(
      id: id,
      fullName: fullName ?? this.fullName,
      email: email,
      phone: phone ?? this.phone,
      city: city ?? this.city,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      role: role,
    );
  }
}

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _tokenKey = 'torqx_auto_jwt_token';
  static const _userKey = 'torqx_auto_auth_user';
  static const _userCityKey = 'user_city';

  String? _cachedToken;
  AuthUser? _cachedUser;
  bool _detectingCityOnSignIn = false;
  final ValueNotifier<AuthUser?> currentUserNotifier = ValueNotifier<AuthUser?>(null);

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
    clientId: kIsWeb
        ? '42709903902-ad8t0dp5aefflc2j3171a82e6a26qahp.apps.googleusercontent.com'
        : null,
    serverClientId: kIsWeb
        ? null
        : '42709903902-ad8t0dp5aefflc2j3171a82e6a26qahp.apps.googleusercontent.com',
  );

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _cachedToken = prefs.getString(_tokenKey);
    final rawUser = prefs.getString(_userKey);
    if (rawUser != null && rawUser.isNotEmpty) {
      try {
        _cachedUser = AuthUser.fromJson(jsonDecode(rawUser) as Map<String, dynamic>);
        currentUserNotifier.value = _cachedUser;
      } catch (_) {}
    }
  }

  Future<String?> getToken() async {
    if (_cachedToken != null && _cachedToken!.isNotEmpty) return _cachedToken;
    final prefs = await SharedPreferences.getInstance();
    _cachedToken = prefs.getString(_tokenKey);
    return _cachedToken;
  }

  Future<AuthUser?> getUser() async {
    if (_cachedUser != null) return _cachedUser;
    await init();
    return _cachedUser;
  }

  Future<bool> isSignedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> _cacheCity(String? city, [SharedPreferences? prefs]) async {
    final trimmed = (city ?? '').trim();
    if (trimmed.isEmpty) return;
    final p = prefs ?? await SharedPreferences.getInstance();
    await p.setString(_userCityKey, trimmed);
  }

  Future<String?> getCachedCity() async {
    final userCity = _cachedUser?.city?.trim();
    if (userCity != null && userCity.isNotEmpty) return userCity;
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_userCityKey)?.trim();
    if (cached != null && cached.isNotEmpty) return cached;
    return null;
  }

  Future<void> _autoDetectAndSyncCityOnSignIn() async {
    if (_detectingCityOnSignIn) return;
    _detectingCityOnSignIn = true;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 3));
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 3));
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission()
            .timeout(const Duration(seconds: 10));
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 10),
          ),
        ).timeout(const Duration(seconds: 10));
      } catch (_) {
        try {
          pos = await Geolocator.getLastKnownPosition()
              .timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      if (pos == null) return;

      final geo = await LocationPickerMapSheet.reverseGeocode(
        pos.latitude,
        pos.longitude,
      );
      final detectedCity = geo.city.trim();
      if (detectedCity.isEmpty) return;

      final currentUser = _cachedUser;
      final token = _cachedToken;
      if (currentUser == null || token == null || token.isEmpty) return;

      await _cacheCity(detectedCity);

      final savedCity = (currentUser.city ?? '').trim();
      if (savedCity.isEmpty ||
          savedCity.toLowerCase() != detectedCity.toLowerCase()) {
        await updateProfile(city: detectedCity);
      }
    } catch (_) {
      // Silent background failure
    } finally {
      _detectingCityOnSignIn = false;
    }
  }

  Future<void> _saveSession(String token, AuthUser user) async {
    _cachedToken = token;
    _cachedUser = user;
    currentUserNotifier.value = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
    await _cacheCity(user.city, prefs);
    PushNotificationService.syncTokenWithBackend();
    OnRoadPriceService.instance.autoDetectStateOnLaunchOrLogin(
      resetManualOverride: true,
    );
    _autoDetectAndSyncCityOnSignIn();
    MyGarageService.instance.syncFromCloud();
    SavedPlacesService.instance.syncFromCloud();
  }

  Future<void> signOut() async {
    final prevUserId = _cachedUser?.id;
    _cachedToken = null;
    _cachedUser = null;
    currentUserNotifier.value = null;
    UsedMarketplaceService.clearMyDealershipCache();
    try {
      if (await _googleSignIn.isSignedIn()) {
        await _googleSignIn.signOut();
      }
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
    await prefs.remove(_userCityKey);
    if (prevUserId != null) {
      await prefs.remove('torqx_my_dealers_cache_$prevUserId');
    }
    await LocalApiCacheService.instance.clearUserCache();
  }

  static const String _mobileUserAgent =
      'TorqXAuto/1.0 (Mobile; Android/iOS) AppleWebKit/537.36';

  Map<String, String> publicHeaders({bool json = true}) => {
        'Accept': 'application/json',
        if (!kIsWeb) 'User-Agent': _mobileUserAgent,
        if (json) 'Content-Type': 'application/json',
      };

  Future<Map<String, String>> authHeaders({bool json = true}) async {
    final token = await getToken();
    return {
      ...publicHeaders(json: json),
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static const Duration _httpTimeout = Duration(seconds: 45);

  Map<String, dynamic> _decodeJsonResponse(http.Response res) {
    final trimmed = res.body.trim();
    if (trimmed.isEmpty) {
      throw Exception(
        'Server returned empty response (HTTP ${res.statusCode}). Please try again.',
      );
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw Exception('Unexpected server response (HTTP ${res.statusCode}).');
    } on FormatException {
      throw Exception(
        'Invalid server response (HTTP ${res.statusCode}). Please try again.',
      );
    }
  }

  Future<void> sendLoginOtp(String email) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/auth/send-login-otp'),
          headers: publicHeaders(),
          body: jsonEncode({'email': email.trim()}),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to send OTP');
    }
  }

  Future<AuthUser> verifyLoginOtp(String email, String otp) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/auth/verify-login-otp'),
          headers: publicHeaders(),
          body: jsonEncode({'email': email.trim(), 'otp': otp.trim()}),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Invalid or expired OTP');
    }
    final token = (data['token'] ?? '').toString();
    final user = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    await _saveSession(token, user);
    return user;
  }

  Future<AuthUser> signUp({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/auth/signup'),
          headers: publicHeaders(),
          body: jsonEncode({
            'full_name': fullName.trim(),
            'fullName': fullName.trim(),
            'email': email.trim(),
            'phone': phone.trim(),
            'password': password,
            'role': 'customer',
          }),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Sign up failed');
    }
    final token = (data['token'] ?? '').toString();
    final user = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    await _saveSession(token, user);
    return user;
  }

  Future<AuthUser?> signInWithGoogle() async {
    if (await _googleSignIn.isSignedIn()) {
      await _googleSignIn.signOut();
    }
    final account = await _googleSignIn.signIn();
    if (account == null) return null;
    final auth = await account.authentication;
    final idToken = auth.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Google sign-in did not return an ID token.');
    }
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/auth/google'),
          headers: publicHeaders(),
          body: jsonEncode({
            'idToken': idToken,
            'role': 'customer',
          }),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Google sign-in failed');
    }
    final token = (data['token'] ?? '').toString();
    final user = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    await _saveSession(token, user);
    return user;
  }

  Future<AuthUser> updateProfile({
    String? fullName,
    String? phone,
    String? city,
  }) async {
    final res = await http
        .put(
          Uri.parse('${ApiConfig.baseUrl}/auth/profile'),
          headers: await authHeaders(),
          body: jsonEncode({
            if (fullName != null) 'full_name': fullName.trim(),
            if (phone != null) 'phone': phone.trim(),
            if (city != null) 'city': city.trim(),
          }),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to update profile');
    }
    final updated = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    _cachedUser = updated;
    currentUserNotifier.value = updated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(updated.toJson()));
    await _cacheCity(updated.city, prefs);
    await LocalApiCacheService.instance.putCached(
      'user_profile_${updated.id}',
      jsonEncode(updated.toJson()),
    );
    return updated;
  }

  Future<AuthUser?> fetchProfile() async {
    final headers = await authHeaders(json: false);
    const retryDelays = [
      Duration(milliseconds: 1500),
      Duration(milliseconds: 3500),
      Duration(milliseconds: 6000),
    ];
    final uri = Uri.parse('${ApiConfig.baseUrl}/auth/profile');
    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      try {
        final res = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 25));
        final trimmed = res.body.trim();
        final lower = trimmed.toLowerCase();
        final isEdge = trimmed.isEmpty ||
            lower.startsWith('<!doctype') ||
            lower.startsWith('<html') ||
            trimmed.startsWith('<') ||
            res.statusCode == 403 ||
            res.statusCode == 502 ||
            res.statusCode == 503 ||
            res.statusCode == 504;
        if (!isEdge) {
          final data = _decodeJsonResponse(res);
          if (res.statusCode >= 200 &&
              res.statusCode < 300 &&
              data['success'] == true &&
              data['user'] is Map) {
            final updated =
                AuthUser.fromJson(Map<String, dynamic>.from(data['user'] as Map));
            _cachedUser = updated;
            currentUserNotifier.value = updated;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_userKey, jsonEncode(updated.toJson()));
            await _cacheCity(updated.city, prefs);
            await LocalApiCacheService.instance.putCached(
              'user_profile_${updated.id}',
              jsonEncode(updated.toJson()),
            );
            return updated;
          }
          return null;
        }
      } catch (_) {}
      if (attempt < retryDelays.length) {
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
    return null;
  }

  Future<AuthUser?> refreshMe() async {
    final token = await getToken();
    if (token == null || token.isEmpty) return null;
    try {
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/auth/me'),
            headers: await authHeaders(json: false),
          )
          .timeout(_httpTimeout);
      final data = _decodeJsonResponse(res);
      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          data['success'] == true &&
          data['user'] is Map<String, dynamic>) {
        final merged = AuthUser.fromJson(data['user'] as Map<String, dynamic>);
        final current = _cachedUser;
        final updated = current == null
            ? merged
            : current.copyWith(
                fullName: merged.fullName,
                avatarUrl: merged.avatarUrl,
                clearAvatar: merged.avatarUrl == null || merged.avatarUrl!.isEmpty,
              );
        _cachedUser = updated;
        currentUserNotifier.value = updated;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_userKey, jsonEncode(updated.toJson()));
        return updated;
      }
    } catch (_) {}
    return _cachedUser;
  }

  Future<String> uploadAvatar(Uint8List bytes, String filename) async {
    final token = await getToken();
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/users/avatar'),
    );
    req.headers.addAll(publicHeaders(json: false));
    if (token != null && token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    req.files.add(
      http.MultipartFile.fromBytes('avatar', bytes, filename: filename),
    );
    final streamed = await req.send().timeout(_httpTimeout);
    final body = await streamed.stream.bytesToString().timeout(_httpTimeout);
    final res = http.Response(body, streamed.statusCode);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to upload profile photo');
    }
    final avatarUrl = (data['avatar_url'] ?? '').toString();
    if (_cachedUser != null) {
      final updated = _cachedUser!.copyWith(avatarUrl: avatarUrl);
      _cachedUser = updated;
      currentUserNotifier.value = updated;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userKey, jsonEncode(updated.toJson()));
    }
    return avatarUrl;
  }

  Future<void> removeAvatar() async {
    final res = await http
        .delete(
          Uri.parse('${ApiConfig.baseUrl}/users/avatar'),
          headers: await authHeaders(json: false),
        )
        .timeout(_httpTimeout);
    final data = _decodeJsonResponse(res);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to remove profile photo');
    }
    if (_cachedUser != null) {
      final updated = _cachedUser!.copyWith(clearAvatar: true);
      _cachedUser = updated;
      currentUserNotifier.value = updated;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userKey, jsonEncode(updated.toJson()));
    }
  }

  /// Ensures user is signed in; opens a centered curved Sign In / Sign Up dialog if not.
  Future<bool> ensureSignedIn(BuildContext context) async {
    if (await isSignedIn()) return true;
    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black54,
      builder: (_) => const _AuthDialog(),
    );
    if (ok == true && context.mounted) {
      final user = await getUser();
      if (user != null && (user.phone ?? '').trim().isEmpty && context.mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black54,
          builder: (_) => _CompleteProfilePhoneDialog(user: user),
        );
      }
    }
    return ok == true;
  }
}

class _CompleteProfilePhoneDialog extends StatefulWidget {
  final AuthUser user;
  const _CompleteProfilePhoneDialog({required this.user});

  @override
  State<_CompleteProfilePhoneDialog> createState() =>
      _CompleteProfilePhoneDialogState();
}

class _CompleteProfilePhoneDialogState
    extends State<_CompleteProfilePhoneDialog> {
  final _phoneCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) {
      setState(() => _error = 'Please enter a valid 10-digit mobile number.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AuthService.instance.updateProfile(
        fullName: widget.user.fullName,
        phone: digits,
        city: widget.user.city,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e
              .toString()
              .replaceFirst(RegExp(r'^(Exception|FormatException|TimeoutException):\s*'), '');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Complete Your Profile',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add your 10-digit mobile number so buyers and garages can reach you.',
              style: TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: InputDecoration(
                labelText: 'Mobile Number',
                prefixText: '+91 ',
                counterText: '',
                border: OutlineInputBorder(borderRadius: radius),
                enabledBorder: OutlineInputBorder(
                  borderRadius: radius,
                  borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: radius,
                  borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0038A8),
                  shape: RoundedRectangleBorder(borderRadius: radius),
                ),
                child: _saving
                    ? const TorqxMuscleCarLoader(compact: true, height: 26)
                    : const Text(
                        'Save & Continue',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: const Text(
                'Skip for now',
                style: TextStyle(color: Color(0xFF6B7280), fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthDialog extends StatefulWidget {
  const _AuthDialog();

  @override
  State<_AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<_AuthDialog> {
  bool _isSignUp = false;
  bool _otpSent = false;
  bool _busy = false;
  bool _googleBusy = false;
  bool _obscurePassword = true;
  String? _error;

  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  InputDecoration _curvedInputDecoration({
    required String label,
    Widget? suffixIcon,
  }) {
    final radius = BorderRadius.circular(14);
    return InputDecoration(
      labelText: label,
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFF0038A8), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFEF4444)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
      ),
    );
  }

  String _formatError(Object e) {
    var msg = e.toString().trim();
    msg = msg.replaceFirst(RegExp(r'^(Exception|FormatException|TimeoutException):\s*'), '');
    if (msg.isEmpty || msg.contains('Future not completed')) {
      return 'Server took too long to respond. Please try again.';
    }
    return msg;
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _googleBusy = true;
      _error = null;
    });
    try {
      final user = await AuthService.instance.signInWithGoogle();
      if (user != null && mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _formatError(e));
      }
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isSignUp) {
        await AuthService.instance.signUp(
          fullName: _nameCtrl.text,
          email: _emailCtrl.text,
          phone: _phoneCtrl.text,
          password: _passCtrl.text,
        );
        if (mounted) Navigator.of(context).pop(true);
      } else if (!_otpSent) {
        await AuthService.instance.sendLoginOtp(_emailCtrl.text);
        if (mounted) setState(() => _otpSent = true);
      } else {
        await AuthService.instance.verifyLoginOtp(_emailCtrl.text, _otpCtrl.text);
        if (mounted) Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _formatError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final anyBusy = _busy || _googleBusy;
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    _isSignUp ? 'Create TorqX Account' : 'Sign in to TorqX Auto',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: const Color(0xFFF3F4F6),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: anyBusy ? null : () => Navigator.of(context).pop(false),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: Color(0xFF4B5563),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _isSignUp
                  ? 'Buy, sell vehicles & chat safely with verified sellers.'
                  : 'Sign in with Google or email OTP to buy, sell & chat.',
              style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: anyBusy ? null : _handleGoogleSignIn,
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0038A8),
                  side: const BorderSide(color: Color(0xFFD1D5DB), width: 1.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _googleBusy
                    ? const TorqxMuscleCarLoader(compact: true, height: 26)
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          _GoogleGBadge(size: 20),
                          SizedBox(width: 10),
                          Text(
                            'Continue with Google',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: const [
                Expanded(child: Divider(color: Color(0xFFE5E7EB), height: 1)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'OR',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
                Expanded(child: Divider(color: Color(0xFFE5E7EB), height: 1)),
              ],
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_isSignUp) ...[
              TextField(
                controller: _nameCtrl,
                decoration: _curvedInputDecoration(label: 'Full Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: _curvedInputDecoration(label: 'Phone Number'),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              enabled: !_otpSent || _isSignUp,
              decoration: _curvedInputDecoration(label: 'Email Address'),
            ),
            if (_isSignUp) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _passCtrl,
                obscureText: _obscurePassword,
                decoration: _curvedInputDecoration(
                  label: 'Password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      color: const Color(0xFF64748B),
                      size: 20,
                    ),
                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: () {
                      setState(() {
                        _obscurePassword = !_obscurePassword;
                      });
                    },
                  ),
                ),
              ),
            ],
            if (!_isSignUp && _otpSent) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                decoration: _curvedInputDecoration(label: '6-Digit Email OTP'),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: anyBusy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0038A8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _busy
                    ? const TorqxMuscleCarLoader(compact: true, height: 26)
                    : Text(
                        _isSignUp
                            ? 'Create Account'
                            : (_otpSent ? 'Verify OTP & Sign In' : 'Send Login OTP'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: anyBusy
                  ? null
                  : () => setState(() {
                        _isSignUp = !_isSignUp;
                        _otpSent = false;
                        _obscurePassword = true;
                        _error = null;
                      }),
              style: TextButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                _isSignUp
                    ? 'Already have an account? Sign In'
                    : 'New to TorqX? Create Free Account',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleGBadge extends StatelessWidget {
  final double size;
  const _GoogleGBadge({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleGPainter(),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.42;
    final strokeWidth = size.width * 0.18;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    // Red top-left arc
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.95, false, paint);

    // Yellow bottom-left arc
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.55, 1.18, false, paint);

    // Green bottom-right arc
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.52, 2.03, false, paint);

    // Blue right arc
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.08, 0.65, false, paint);

    // Blue horizontal crossbar
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(center.dx + radius + strokeWidth * 0.45, center.dy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
