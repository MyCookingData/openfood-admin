import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Envoie les notifications Push FCM via l'API OVH lors des actions Admin sur une commande.
class OrderPushService {
  static const String _endpoint = 'https://openfood.fr/api/send_order_notification.php';

  static Future<void> notifyStatusChanged({
    required String orderId,
    required int status,
    int? prepTimeMinutes,
  }) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final payload = <String, dynamic>{
        'orderId': orderId,
        'event': 'status_changed',
        'status': status,
        'prepTimeMinutes': ?prepTimeMinutes,
      };

      await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('OrderPushService warning ($orderId): $e');
    }
  }

  static Future<void> notifyDriverAssigned({
    required String orderId,
    String? driverName,
  }) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final cleanName = driverName?.trim();
      final payload = <String, dynamic>{
        'orderId': orderId,
        'event': 'driver_assigned',
        'status': 2,
        if (cleanName != null && cleanName.isNotEmpty) 'driverName': cleanName,
      };

      await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('OrderPushService notifyDriverAssigned warning ($orderId): $e');
    }
  }
}
