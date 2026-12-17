import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'seller_notification_copy.dart';

@pragma('vm:entry-point')
Future<void> sellerFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp();
}

class SellerPushNotifications {
  SellerPushNotifications._();

  static const String _channelId = 'qamvio_seller_orders';
  static const String _channelName = 'د نویو فرمایشونو خبرتیاوې';
  static const String _channelDescription =
      'د QAMVIO SELLER د نویو فرمایشونو خبرتیاوې';

  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static bool _firebaseReady = false;
  static bool _localNotificationsReady = false;
  static String? _activeUserId;
  static String? _activeShopId;
  static SupabaseClient? _supabase;
  static StreamSubscription<String>? _tokenRefreshSubscription;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<RemoteMessage>? _openedSubscription;

  static Future<void> initializeFirebase() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(
        sellerFirebaseMessagingBackgroundHandler,
      );

      try {
        await _localNotifications.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
        );
        final androidNotifications = _localNotifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await androidNotifications?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            _channelName,
            description: _channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        _localNotificationsReady = true;
      } catch (error) {
        // FCM remains available; foreground messages fall back to an in-app banner.
        debugPrint('QAMVIO local notification setup failed: $error');
      }

      _firebaseReady = true;
    } catch (error) {
      // Keep login and other app features usable if Firebase is not configured.
      debugPrint('QAMVIO Seller Firebase initialization failed: $error');
      _firebaseReady = false;
    }
  }

  static Future<void> registerForSeller({
    required SupabaseClient supabase,
    required String shopId,
  }) async {
    if (!_firebaseReady) return;

    final user = supabase.auth.currentUser;
    if (user == null) return;

    _supabase = supabase;
    _activeUserId = user.id;
    _activeShopId = shopId;

    try {
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('QAMVIO Seller push notifications are disabled by the user.');
        return;
      }

      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(
          supabase: supabase,
          userId: user.id,
          shopId: shopId,
          token: token,
        );
      }

      _tokenRefreshSubscription ??=
          FirebaseMessaging.instance.onTokenRefresh.listen((nextToken) {
        final client = _supabase;
        final activeUserId = _activeUserId;
        final activeShopId = _activeShopId;
        if (client == null ||
            activeUserId == null ||
            activeShopId == null) {
          return;
        }
        unawaited(
          _registerToken(
            supabase: client,
            userId: activeUserId,
            shopId: activeShopId,
            token: nextToken,
          ),
        );
      });

      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen((message) {
        unawaited(_showForegroundNotification(message));
      });
      _openedSubscription ??=
          FirebaseMessaging.onMessageOpenedApp.listen(_showMessage);

      final initialMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        _showMessage(initialMessage);
      }
    } catch (error) {
      // Push setup must never prevent the seller from using the app.
      debugPrint('QAMVIO Seller push registration failed: $error');
    }
  }

  static Future<void> _registerToken({
    required SupabaseClient supabase,
    required String userId,
    required String shopId,
    required String token,
  }) async {
    if (supabase.auth.currentUser?.id != userId) return;

    await supabase.rpc(
      'qm_register_seller_push_token',
      params: {
        'p_shop_id': shopId,
        'p_fcm_token': token,
      },
    );
  }

  static String _messageTitle(RemoteMessage message) {
    return sellerNotificationTitle(
      message.notification?.title ??
          message.data['title']?.toString() ??
          'QAMVIO SELLER',
    );
  }

  static String _messageBody(RemoteMessage message) {
    return sellerNotificationBody(
      message.notification?.body ??
          message.data['body']?.toString() ??
          'تاسو نوې خبرتیا لرئ.',
    );
  }

  static Future<void> _showForegroundNotification(
    RemoteMessage message,
  ) async {
    final title = _messageTitle(message);
    final body = _messageBody(message);

    if (_localNotificationsReady) {
      try {
        await _localNotifications.show(
          id: message.messageId?.hashCode ??
              DateTime.now().millisecondsSinceEpoch,
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              _channelName,
              channelDescription: _channelDescription,
              importance: Importance.max,
              priority: Priority.high,
              playSound: true,
              enableVibration: true,
              category: AndroidNotificationCategory.message,
            ),
          ),
          payload: message.data['order_no']?.toString(),
        );
        return;
      } catch (error) {
        debugPrint('QAMVIO foreground notification display failed: $error');
      }
    }

    _showSnackBar(title, body);
  }

  static void _showMessage(RemoteMessage message) {
    _showSnackBar(_messageTitle(message), _messageBody(message));
  }

  static void _showSnackBar(String title, String body) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(body.isEmpty ? title : '$title\\n$body'),
          duration: const Duration(seconds: 6),
        ),
      );
  }

  static Future<void> unregister(SupabaseClient supabase) async {
    final user = supabase.auth.currentUser;
    if (_firebaseReady && user != null) {
      try {
        final token = await FirebaseMessaging.instance.getToken();
        if (token != null && token.isNotEmpty) {
          await supabase.rpc(
            'qm_unregister_seller_push_token',
            params: {'p_fcm_token': token},
          );
        }
      } catch (error) {
        debugPrint('QAMVIO Seller push token cleanup failed: $error');
      }
    }

    if (_activeUserId == user?.id) {
      _activeUserId = null;
      _activeShopId = null;
      _supabase = null;
    }
  }
}
