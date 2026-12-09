import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/compare_screen.dart';
import 'screens/home_screen.dart';
import 'screens/sos_garages_screen.dart';
import 'screens/used_marketplace_screen.dart';
import 'services/auth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AuthService.instance.init();
  runApp(const TorqXAutoApp());
}

class TorqXAutoApp extends StatelessWidget {
  const TorqXAutoApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF0038A8);
    const accent = Color(0xFFE11D48);
    const surface = Color(0xFFF2F3F5);

    return MaterialApp(
      title: 'TorqX Auto',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          secondary: accent,
          surface: surface,
        ),
        scaffoldBackgroundColor: surface,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF2F3F5),
          foregroundColor: Color(0xFF111827),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 3,
          indicatorColor: const Color(0xFFEFF6FF),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? primary : const Color(0xFF4B5563),
            );
          }),
        ),
      ),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();
  final GlobalKey<SosGaragesScreenState> _sosKey =
      GlobalKey<SosGaragesScreenState>();
  int _currentIndex = 0;
  String _activeCategory = 'car';
  DateTime? _lastBackPressTime;

  void _openSosTab() {
    setState(() => _currentIndex = 3);
    _sosKey.currentState?.refreshIfEmpty();
  }

  void _openUsedTab() {
    setState(() => _currentIndex = 1);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        key: _homeKey,
        onOpenSosTab: _openSosTab,
        onOpenUsedTab: _openUsedTab,
        onCategoryChanged: (cat) {
          if (_activeCategory != cat) {
            setState(() => _activeCategory = cat);
          }
        },
      ),
      const UsedMarketplaceScreen(),
      CompareScreen(category: _activeCategory),
      SosGaragesScreen(key: _sosKey),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        // 1. If on Compare (1) or SOS Garages (2), go back to Explore Home (0) first
        if (_currentIndex != 0) {
          setState(() => _currentIndex = 0);
          return;
        }

        // 2. If on Explore Home with active search or keyboard focus, clear search first
        if (_homeKey.currentState?.hasActiveSearchOrFilter ?? false) {
          _homeKey.currentState?.clearSearchAndReset();
          return;
        }

        // 3. Already on clean Explore Home -> require 2 back presses within 2 seconds to exit
        final now = DateTime.now();
        if (_lastBackPressTime == null ||
            now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
          _lastBackPressTime = now;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Press back again to exit'),
                duration: Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          return;
        }

        SystemNavigator.pop();
      },
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: pages,
        ),
        bottomNavigationBar: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 3,
            indicatorColor: _currentIndex == 3
                ? const Color(0xFFFFF1F2)
                : const Color(0xFFEFF6FF),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              final activeColor = _currentIndex == 3
                  ? const Color(0xFFE11D48)
                  : const Color(0xFF0038A8);
              return TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? activeColor : const Color(0xFF4B5563),
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (idx) {
              setState(() => _currentIndex = idx);
              if (idx == 3) {
                _sosKey.currentState?.refreshIfEmpty();
              }
            },
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 3,
            indicatorColor: _currentIndex == 3
                ? const Color(0xFFFFF1F2)
                : const Color(0xFFEFF6FF),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.explore_outlined, color: Color(0xFF4B5563)),
                selectedIcon: Icon(Icons.explore, color: Color(0xFF0038A8)),
                label: 'Explore',
              ),
              NavigationDestination(
                icon: Icon(Icons.directions_car_outlined, color: Color(0xFF4B5563)),
                selectedIcon: Icon(Icons.directions_car, color: Color(0xFF0038A8)),
                label: 'Used',
              ),
              NavigationDestination(
                icon: Icon(
                  Icons.compare_arrows_outlined,
                  color: Color(0xFF4B5563),
                ),
                selectedIcon:
                    Icon(Icons.compare_arrows, color: Color(0xFF0038A8)),
                label: 'Compare',
              ),
              NavigationDestination(
                icon: Icon(Icons.sos_outlined, color: Color(0xFF4B5563)),
                selectedIcon: Icon(Icons.sos, color: Color(0xFFE11D48)),
                label: 'SOS Garages',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
