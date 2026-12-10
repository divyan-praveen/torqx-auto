import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../screens/used_chat_thread_screen.dart';
import 'auth_service.dart';

class PushNotificationService {
  PushNotificationService._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static int? activeChatId;
  static bool _initialized = false;

  static const AndroidNotificationChannel _chatChannel =
      AndroidNotificationChannel(
    'torqx_chat_channel',
    'Marketplace Chat Messages',
    description: 'Notifications for buyer & seller messages and offers.',
    importance: Importance.high,
  );

  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    if (_initialized || kIsWeb) return;

    try {
      await Firebase.initializeApp();
    } catch (_) {
      // Firebase not configured on this build; skip FCM gracefully.
      return;
    }

    _initialized = true;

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

      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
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
    } catch (_) {}
  }

  static Future<void> syncTokenWithBackend() async {
    if (!_initialized || kIsWeb) return;
    try {
      if (!await AuthService.instance.isSignedIn()) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendTokenToServer(token);
      }
    } catch (_) {}
  }

  static Future<void> _sendTokenToServer(String fcmToken) async {
    try {
      if (!await AuthService.instance.isSignedIn()) return;
      await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/users/fcm-token'),
            headers: await AuthService.instance.authHeaders(),
            body: jsonEncode({'fcm_token': fcmToken}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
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
    if (body.isEmpty && title.isEmpty) return;

    _localNotifications.show(
      chatId ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _chatChannel.id,
          _chatChannel.name,
          channelDescription: _chatChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      payload: jsonEncode(data),
    );
  }

  static void _handleNotificationTap(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type != null && type != 'used_chat') return;
    final chatId = int.tryParse('${data['chat_id'] ?? ''}');
    if (chatId == null || chatId <= 0) return;

    final nav = navigatorKey.currentState;
    if (nav == null) return;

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
