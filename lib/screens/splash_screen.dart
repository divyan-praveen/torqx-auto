import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../widgets/torqx_muscle_car_loader.dart';
import 'onboarding_screen.dart';

/// Full-width in-app splash screen displaying the wide TORQX AUTO logo
/// and the animated TorqX Navy Blue muscle car loader before entering the app.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.showOnboarding});

  final bool showOnboarding;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _navTimer = Timer(const Duration(milliseconds: 1500), _navigateNext);
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    super.dispose();
  }

  void _navigateNext() {
    if (!mounted) return;
    final Widget destination = widget.showOnboarding
        ? const OnboardingScreen()
        : const MainShell();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => destination,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Image.asset(
                    'assets/splash_logo.png',
                    width: double.infinity,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 42,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TorqxMuscleCarLoader(height: 82, compact: true),
                    SizedBox(height: 8),
                    Text(
                      'LOADING...',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.0,
                        color: Color(0xFF6B7280),
                      ),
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
}
