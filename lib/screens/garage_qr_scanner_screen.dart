import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../config/api_config.dart';
import 'qr_customer_checkin_screen.dart';

class GarageQrScannerScreen extends StatefulWidget {
  const GarageQrScannerScreen({super.key});

  @override
  State<GarageQrScannerScreen> createState() => _GarageQrScannerScreenState();
}

class _GarageQrScannerScreenState extends State<GarageQrScannerScreen> {
  static const Color _navy = Color(0xFF0038A8);

  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );

  bool _isHandlingScan = false;
  bool _torchOn = false;
  DateTime? _lastInvalidWarningAt;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? _extractValidGarageId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;

    final scannedHost = uri.host.toLowerCase();
    final apiHost = Uri.tryParse(ApiConfig.baseUrl)?.host.toLowerCase() ?? '';
    if (scannedHost != 'torqx-backend.onrender.com' &&
        (apiHost.isEmpty || scannedHost != apiHost)) {
      return null;
    }

    final match = RegExp(r'^/checkin/(\d+)/?$').firstMatch(uri.path);
    if (match == null) return null;
    final id = int.tryParse(match.group(1) ?? '');
    if (id == null || id <= 0) return null;
    return id;
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_isHandlingScan) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final garageId = _extractValidGarageId(raw);
      if (garageId != null) {
        _isHandlingScan = true;
        await _controller.stop();
        if (!mounted) return;
        await Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => QrCustomerCheckinScreen(garageId: garageId),
          ),
        );
        return;
      }
    }

    final now = DateTime.now();
    if (_lastInvalidWarningAt == null ||
        now.difference(_lastInvalidWarningAt!) >
            const Duration(milliseconds: 2500)) {
      _lastInvalidWarningAt = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('This is not a valid TorqX Garage QR code.'),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Text('Scan Garage QR'),
        actions: [
          IconButton(
            tooltip: _torchOn ? 'Turn off flash' : 'Turn on flash',
            icon: Icon(
              _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
            ),
            onPressed: () async {
              await _controller.toggleTorch();
              if (mounted) {
                setState(() => _torchOn = !_torchOn);
              }
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white,
                      width: 3,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'Scan a TorqX Garage QR code to check in',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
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
