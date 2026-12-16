import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../screens/my_used_listings_screen.dart';
import '../screens/used_chat_thread_screen.dart';
import 'auth_service.dart';

class PushNotificationService {
  PushNotificationService._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static int? activeChatId;
  static bool _firebaseInitialized = false;
  static bool _localInitialized = false;

  static const AndroidNotificationChannel _chatChannel =
      AndroidNotificationChannel(
    'torqx_chat_alerts_v2',
    'Marketplace Messages',
    description: 'High-priority notifications for buyer enquiries and chat messages.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static Future<void> _ensureLocalNotificationsInitialized() async {
    if (_localInitialized || kIsWeb) return;
    _localInitialized = true;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings();
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      );

      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (details) {
          final payload = details.payload;
          if (payload != null && payload.isNotEmpty) {
            try {
              final data = jsonDecode(payload) as Map<String, dynamic>;
              _handleNotificationTap(data);
            } catch (_) {}
          }
        },
      );

      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_chatChannel);
    } catch (e) {
      debugPrint('[PushNotificationService] Local notifications init error: $e');
    }
  }

  static Future<void> init() async {
    if (kIsWeb) return;

    await _ensureLocalNotificationsInitialized();
    if (_firebaseInitialized) return;

    try {
      final app = Firebase.apps.isNotEmpty
          ? Firebase.app()
          : await Firebase.initializeApp();
      _firebaseInitialized = true;
      debugPrint('[FCM] Firebase.initializeApp() succeeded: ${app.name}');
    } catch (e) {
      debugPrint('[FCM] Firebase.initializeApp() failed: $e');
      return;
    }

    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();

      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        debugPrint('[PushNotificationService] FCM token refreshed (len=${token.length})');
        _sendTokenToServer(token);
      });

      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        _handleNotificationTap(msg.data);
      });

      final initialMsg = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMsg != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleNotificationTap(initialMsg.data);
        });
      }

      await syncTokenWithBackend();
    } catch (e) {
      debugPrint('[PushNotificationService] FCM setup error: $e');
    }
  }

  static Future<void> syncTokenWithBackend() async {
    if (!_firebaseInitialized || kIsWeb) return;
    int? userId;
    try {
      if (!await AuthService.instance.isSignedIn()) return;
      final user = await AuthService.instance.getUser();
      userId = user?.id;
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('[FCM] User=$userId TokenSynced=false (token null/empty)');
        return;
      }
      final synced = await _sendTokenToServer(token);
      final prefix = token.length > 16 ? token.substring(0, 16) : token;
      debugPrint('[FCM] User=$userId TokenSynced=$synced ($prefix...)');
    } catch (e) {
      debugPrint('[FCM] User=$userId TokenSynced=false ($e)');
    }
  }

  static Future<bool> _sendTokenToServer(String fcmToken) async {
    try {
      if (!await AuthService.instance.isSignedIn()) return false;
      final res = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/users/fcm-token'),
            headers: await AuthService.instance.authHeaders(),
            body: jsonEncode({'fcm_token': fcmToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        debugPrint('[FCM] Token sync HTTP ${res.statusCode}: ${res.body}');
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('[FCM] Failed to sync token to backend: $e');
      return false;
    }
  }

  static Future<void> showLocalChatAlert({
    int? chatId,
    required String title,
    required String body,
    Map<String, dynamic> data = const {},
  }) async {
    if (kIsWeb) return;
    if (chatId != null && activeChatId == chatId) return;
    if (body.isEmpty && title.isEmpty) return;

    await _ensureLocalNotificationsInitialized();
    await _localNotifications.show(
      chatId ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _chatChannel.id,
          _chatChannel.name,
          channelDescription: _chatChannel.description,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(data),
    );
  }

  static void _onForegroundMessage(RemoteMessage message) {
    final data = message.data;
    final chatId = int.tryParse('${data['chat_id'] ?? ''}');
    if (chatId != null && activeChatId == chatId) {
      return;
    }

    final notification = message.notification;
    final title = notification?.title ?? data['title']?.toString() ?? 'TorqX Auto';
    final body = notification?.body ?? data['body']?.toString() ?? '';
    showLocalChatAlert(
      chatId: chatId,
      title: title,
      body: body,
      data: data,
    );
  }

  static void _handleNotificationTap(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    if (type == 'listing_renewal_due') {
      nav.push(
        MaterialPageRoute(
          builder: (_) => const MyUsedListingsScreen(),
        ),
      );
      return;
    }

    if (type != null && type != 'used_chat') return;
    final chatId = int.tryParse('${data['chat_id'] ?? ''}');
    if (chatId == null || chatId <= 0) return;

    if (activeChatId == chatId) return;

    nav.push(
      MaterialPageRoute(
        builder: (_) => UsedChatThreadScreen(
          chatId: chatId,
          title: 'Marketplace Chat',
          isSeller: false,
        ),
      ),
    );
  }
}
