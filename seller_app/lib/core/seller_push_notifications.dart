import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

@pragma('vm:entry-point')
Future<void> sellerFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp();
}

class SellerPushNotifications {
  SellerPushNotifications._();

  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static bool _firebaseReady = false;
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

      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen(
        _showMessage,
      );
      _openedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
        _showMessage,
      );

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

  static void _showMessage(RemoteMessage message) {
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'QAMVIO SELLER';
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        'تاسو نوې خبرتیا لرئ.';
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(body.isEmpty ? title : '$title\n$body'),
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
