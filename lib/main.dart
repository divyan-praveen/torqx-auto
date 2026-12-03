import 'package:flutter/material.dart';

import 'screens/compare_screen.dart';
import 'screens/home_screen.dart';
import 'screens/sos_garages_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TorqXAutoApp());
}

class TorqXAutoApp extends StatelessWidget {
  const TorqXAutoApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF0038A8);
    const accent = Color(0xFFE11D48);
    const surface = Color(0xFFF8FAFC);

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
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF0F172A),
          elevation: 0,
          scrolledUnderElevation: 1,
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
  int _currentIndex = 0;
  String _activeCategory = 'car';

  void _openSosTab() {
    setState(() => _currentIndex = 2);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        onOpenSosTab: _openSosTab,
        onCategoryChanged: (cat) {
          if (_activeCategory != cat) {
            setState(() => _activeCategory = cat);
          }
        },
      ),
      CompareScreen(category: _activeCategory),
      const SosGaragesScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFF0038A8).withValues(alpha: 0.12),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore, color: Color(0xFF0038A8)),
            label: 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.compare_arrows_outlined),
            selectedIcon: Icon(Icons.compare_arrows, color: Color(0xFF0038A8)),
            label: 'Compare',
          ),
          NavigationDestination(
            icon: Icon(Icons.sos_outlined),
            selectedIcon: Icon(Icons.sos, color: Color(0xFFE11D48)),
            label: 'SOS Garages',
          ),
        ],
      ),
    );
  }
}
