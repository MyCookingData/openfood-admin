import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'web_alert_bridge.dart';

class DriverPushResult {
  final bool success;
  final int targetCount;
  final int sentCount;
  final int failedCount;
  final String? error;

  const DriverPushResult({
    required this.success,
    this.targetCount = 0,
    this.sentCount = 0,
    this.failedCount = 0,
    this.error,
  });
}

/// Service Admin de suivi des livreurs : déconnexion à distance, push mise à jour FCM et SMS/WhatsApp.
class DriverAdminService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _pushEndpoint = 'https://openfood.fr/api/send_driver_notification.php';

  static const String defaultPlayStoreUrl =
      'https://play.google.com/store/apps/details?id=openfood.app';
  static const String defaultAppStoreUrl =
      'https://apps.apple.com/app/openfood/id6737152431';

  /// Passe un livreur hors ligne à distance et optionnellement déconnecte son compte Firebase Auth sur son appareil.
  static Future<void> disconnectDriver({
    required String driverId,
    required bool forceSignOut,
    String? reason,
  }) async {
    final cleanReason = (reason ?? '').trim();
    final Map<String, dynamic> updateData = {
      'isOnline': false,
      'offlineAt': FieldValue.serverTimestamp(),
      'lastSeenAt': FieldValue.serverTimestamp(),
      'disconnectedByAdminAt': FieldValue.serverTimestamp(),
      if (cleanReason.isNotEmpty) 'disconnectReason': cleanReason,
      if (forceSignOut) 'forceSignOutAt': FieldValue.serverTimestamp(),
    };

    await _firestore
        .collection('users')
        .doc(driverId)
        .set(updateData, SetOptions(merge: true));

    unawaited(
      sendDriverPush(
        type: 'force_offline',
        driverId: driverId,
        message: forceSignOut
            ? (cleanReason.isNotEmpty
                ? 'Votre session a été déconnectée par OpenFood : $cleanReason'
                : 'Votre session livreur a été déconnectée par l’administration OpenFood.')
            : (cleanReason.isNotEmpty
                ? 'Vous avez été passé hors ligne par OpenFood : $cleanReason'
                : 'Vous avez été passé hors ligne par l’administration OpenFood.'),
      ),
    );
  }

  /// Envoie une notification Push FCM HTTP v1 (demande de mise à jour, message, déconnexion) via OVH PHP.
  static Future<DriverPushResult> sendDriverPush({
    required String type,
    String? driverId,
    bool sendToAll = false,
    String? message,
    String? latestVersion,
  }) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        return const DriverPushResult(
          success: false,
          error: 'Authentification Admin requise.',
        );
      }

      final payload = <String, dynamic>{
        'type': type,
        'sendToAll': sendToAll,
        if (driverId != null && driverId.isNotEmpty) 'driverId': driverId,
        if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
        if (latestVersion != null && latestVersion.trim().isNotEmpty)
          'latestVersion': latestVersion.trim(),
      };

      final response = await http
          .post(
            Uri.parse(_pushEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(response.body);
      if (response.statusCode != 200 || decoded is! Map || decoded['success'] != true) {
        final err = (decoded is Map ? decoded['error']?.toString() : null) ??
            'Erreur serveur (HTTP ${response.statusCode})';
        return DriverPushResult(success: false, error: err);
      }

      if (type == 'app_update' && driverId != null && driverId.isNotEmpty) {
        await _firestore.collection('users').doc(driverId).set(
          {'lastUpdateRequestAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        );
      }

      return DriverPushResult(
        success: true,
        targetCount: (decoded['targetCount'] as num?)?.toInt() ?? 0,
        sentCount: (decoded['sentCount'] as num?)?.toInt() ?? 0,
        failedCount: (decoded['failedCount'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      debugPrint('DriverAdminService.sendDriverPush error: $e');
      return DriverPushResult(success: false, error: e.toString());
    }
  }

  static String buildUpdateSmsText({
    String? driverName,
    String? latestVersion,
    String playStoreUrl = defaultPlayStoreUrl,
    String appStoreUrl = defaultAppStoreUrl,
  }) {
    final greeting = (driverName != null && driverName.trim().isNotEmpty)
        ? 'Bonjour ${driverName.trim()},'
        : 'Bonjour,';
    final verStr = (latestVersion != null && latestVersion.trim().isNotEmpty)
        ? ' (v${latestVersion.trim()})'
        : '';
    return '$greeting\n'
        'Une nouvelle mise à jour$verStr de l’application OpenFood Livreur est disponible. '
        'Merci de la mettre à jour pour recevoir les dernières courses et notifications :\n'
        '• Android : $playStoreUrl\n'
        '• iPhone : $appStoreUrl\n'
        'À très vite sur la route — L’équipe OpenFood';
  }

  static String? normalizePhoneForWhatsApp(String? rawPhone) {
    if (rawPhone == null) return null;
    var digits = rawPhone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return null;
    if (digits.startsWith('+')) {
      digits = digits.substring(1);
    } else if (digits.startsWith('0') && digits.length == 10) {
      // Martinique / France par défaut si numéro local 06/05
      digits = digits.startsWith('0696') ? '596${digits.substring(1)}' : '33${digits.substring(1)}';
    }
    return digits.length >= 8 ? digits : null;
  }

  static bool openSmsComposer(String phone, String body) {
    final cleanPhone = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = 'sms:$cleanPhone?body=${Uri.encodeComponent(body)}';
    return openExternalWebUrl(uri);
  }

  static bool openWhatsAppComposer(String phone, String body) {
    final waNum = normalizePhoneForWhatsApp(phone);
    if (waNum == null) return false;
    final uri = 'https://wa.me/$waNum?text=${Uri.encodeComponent(body)}';
    return openExternalWebUrl(uri);
  }
}
