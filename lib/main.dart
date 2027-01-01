import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/compare_screen.dart';
import 'screens/home_screen.dart';
import 'screens/qr_customer_checkin_screen.dart';
import 'screens/sos_garages_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/used_marketplace_screen.dart';
import 'services/auth_service.dart';
import 'services/on_road_price_service.dart';
import 'services/push_notification_service.dart';
import 'services/used_marketplace_service.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint('[FCM Background] Received: ${message.messageId}');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    } catch (e) {
      debugPrint('[FCM] Firebase.initializeApp() in main failed: $e');
    }
  }
  await AuthService.instance.init();
  await PushNotificationService.init();
  final prefs = await SharedPreferences.getInstance();
  final hasSeenOnboarding =
      prefs.getBool('has_seen_torqx_auto_onboarding') ?? false;
  runApp(TorqXAutoApp(showOnboarding: !hasSeenOnboarding));
}

class TorqXAutoApp extends StatelessWidget {
  const TorqXAutoApp({super.key, this.showOnboarding = false});

  final bool showOnboarding;

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF0038A8);
    const accent = Color(0xFFE11D48);
    const surface = Color(0xFFF2F3F5);

    return MaterialApp(
      navigatorKey: PushNotificationService.navigatorKey,
      title: 'TorqX Auto',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          secondary: accent,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: surface,
        cardColor: Colors.white,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: primary, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEF4444)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        cardTheme: CardThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0038A8),
          foregroundColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          iconTheme: IconThemeData(color: Colors.white, size: 22),
          actionsIconTheme: IconThemeData(color: Colors.white, size: 22),
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        tabBarTheme: const TabBarThemeData(
          labelColor: Color(0xFF0038A8),
          unselectedLabelColor: Color(0xFF6B7280),
          indicatorColor: Color(0xFF0038A8),
          dividerColor: Color(0xFFE5E7EB),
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
              color: selected ? primary : const Color(0xFF6B7280),
            );
          }),
        ),
      ),
      home: SplashScreen(showOnboarding: showOnboarding),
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
  final Set<int> _visitedTabs = {0};
  String _activeCategory = 'car';
  DateTime? _lastBackPressTime;
  Timer? _unreadPollTimer;
  int? _lastUnreadCount;
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;
  String? _lastHandledDeepLink;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
    _syncPushTokenOnStart();
    OnRoadPriceService.instance.autoDetectStateOnLaunchOrLogin();
    _checkUnreadChats();
    _unreadPollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkUnreadChats(),
    );
  }

  Future<void> _initDeepLinks() async {
    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleIncomingUri(initialUri);
        });
      }
    } catch (e) {
      debugPrint('[AppLinks] getInitialLink error: $e');
    }
    _linkSub = _appLinks.uriLinkStream.listen(
      _handleIncomingUri,
      onError: (err) => debugPrint('[AppLinks] stream error: $err'),
    );
  }

  void _handleIncomingUri(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && segments[0] == 'checkin') {
      final garageId = int.tryParse(segments[1]);
      if (garageId != null && garageId > 0) {
        final key = '${uri.path}#$garageId';
        if (_lastHandledDeepLink == key) return;
        _lastHandledDeepLink = key;
        Future.delayed(const Duration(seconds: 2), () {
          if (_lastHandledDeepLink == key) _lastHandledDeepLink = null;
        });
        if (!mounted) return;
        Navigator.of(context)
            .push(
              MaterialPageRoute(
                builder: (_) => QrCustomerCheckinScreen(garageId: garageId),
              ),
            )
            .then((_) {
          _homeKey.currentState?.refreshActiveVisits();
        });
      }
    }
  }

  Future<void> _syncPushTokenOnStart() async {
    if (await AuthService.instance.isSignedIn()) {
      await PushNotificationService.syncTokenWithBackend();
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    _unreadPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkUnreadChats() async {
    if (!await AuthService.instance.isSignedIn()) {
      _lastUnreadCount = null;
      return;
    }
    try {
      final res = await UsedMarketplaceService.instance.fetchChats();
      final totalUnread =
          res.buying.fold<int>(0, (s, c) => s + c.buyerUnreadCount) +
          res.selling.fold<int>(0, (s, c) => s + c.sellerUnreadCount);

      if (_lastUnreadCount != null &&
          totalUnread > _lastUnreadCount! &&
          PushNotificationService.activeChatId == null) {
        final unreadThreads = [
          ...res.selling.where((c) => c.sellerUnreadCount > 0),
          ...res.buying.where((c) => c.buyerUnreadCount > 0),
        ];
        final latest = unreadThreads.isNotEmpty ? unreadThreads.first : null;
        final vehicleTitle = latest == null
            ? ''
            : [
                if (latest.mfgYear > 0) '${latest.mfgYear}',
                if (latest.brand.isNotEmpty) latest.brand,
                if (latest.modelName.isNotEmpty) latest.modelName,
              ].join(' ');
        await PushNotificationService.showLocalChatAlert(
          chatId: latest?.id,
          title: vehicleTitle.isNotEmpty
              ? vehicleTitle
              : 'New Marketplace Message',
          body: (latest?.lastMessageText?.isNotEmpty ?? false)
              ? latest!.lastMessageText!
              : 'You have $totalUnread unread chat message${totalUnread == 1 ? '' : 's'}.',
          data: {
            'type': 'used_chat',
            if (latest != null) 'chat_id': '${latest.id}',
          },
        );
      }
      _lastUnreadCount = totalUnread;
    } catch (_) {}
  }

  void _openSosTab() {
    setState(() {
      _visitedTabs.add(3);
      _currentIndex = 3;
    });
    _sosKey.currentState?.refreshIfEmpty();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        key: _homeKey,
        onOpenSosTab: _openSosTab,
        onCategoryChanged: (cat) {
          if (_activeCategory != cat) {
            setState(() => _activeCategory = cat);
          }
        },
      ),
      UsedMarketplaceScreen(category: _activeCategory),
      CompareScreen(category: _activeCategory),
      SosGaragesScreen(key: _sosKey),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        // 0. If any sub-screen (e.g., EV Charging) is pushed on the Navigator, pop it first
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return;
        }

        // 1. If on Used (1), Compare (2), or SOS Garages (3), go back to Explore Home (0) first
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
          children: [
            for (int i = 0; i < pages.length; i++)
              _visitedTabs.contains(i) ? pages[i] : const SizedBox.shrink(),
          ],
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
                color: selected ? activeColor : const Color(0xFF6B7280),
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (idx) {
              setState(() {
                _visitedTabs.add(idx);
                _currentIndex = idx;
              });
              if (idx == 0) {
                _homeKey.currentState?.refreshActiveVisits();
              } else if (idx == 3) {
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
                icon: Icon(Icons.explore_outlined, color: Color(0xFF6B7280)),
                selectedIcon: Icon(Icons.explore, color: Color(0xFF0038A8)),
                label: 'Explore',
              ),
              NavigationDestination(
                icon: Icon(Icons.directions_car_outlined, color: Color(0xFF6B7280)),
                selectedIcon: Icon(Icons.directions_car, color: Color(0xFF0038A8)),
                label: 'Used',
              ),
              NavigationDestination(
                icon: Icon(
                  Icons.compare_arrows_outlined,
                  color: Color(0xFF6B7280),
                ),
                selectedIcon:
                    Icon(Icons.compare_arrows, color: Color(0xFF0038A8)),
                label: 'Compare',
              ),
              NavigationDestination(
                icon: Icon(Icons.sos_outlined, color: Color(0xFF6B7280)),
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
