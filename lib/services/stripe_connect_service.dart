import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class StripeConnectLinkResult {
  final String accountId;
  final bool created;
  final String onboardingUrl;
  final int? expiresAt;

  const StripeConnectLinkResult({
    required this.accountId,
    required this.created,
    required this.onboardingUrl,
    this.expiresAt,
  });
}

class StripeConnectStatus {
  final bool connectedToPlatform;
  final String accountId;
  final String? type;
  final String? email;
  final bool detailsSubmitted;
  final bool chargesEnabled;
  final bool payoutsEnabled;
  final String transfersStatus;
  final String cardPaymentsStatus;
  final List<String> currentlyDue;
  final String? error;

  const StripeConnectStatus({
    required this.connectedToPlatform,
    required this.accountId,
    this.type,
    this.email,
    this.detailsSubmitted = false,
    this.chargesEnabled = false,
    this.payoutsEnabled = false,
    this.transfersStatus = 'inactive',
    this.cardPaymentsStatus = 'inactive',
    this.currentlyDue = const [],
    this.error,
  });

  bool get isReadyForPayouts => connectedToPlatform && payoutsEnabled && transfersStatus == 'active';
}

class StripeConnectEmailResult {
  final String to;
  final String accountId;
  final String onboardingUrl;

  const StripeConnectEmailResult({
    required this.to,
    required this.accountId,
    required this.onboardingUrl,
  });
}

/// Client for Admin Stripe Connect Express onboarding, status checks, and invitations.
class StripeConnectService {
  static const String _endpoint = 'https://openfood.fr/api/stripe_connect.php';

  static Future<Map<String, dynamic>> _postAction(Map<String, dynamic> body) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('Session expirée. Veuillez vous reconnecter.');
    }

    final response = await http.post(
      Uri.parse(_endpoint),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        'X-Firebase-Token': token,
      },
      body: jsonEncode(body),
    );

    Map<String, dynamic> decoded = {};
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    } catch (_) {
      throw Exception('Réponse serveur invalide (HTTP ${response.statusCode}).');
    }

    if (response.statusCode != 200 || decoded['success'] != true) {
      final onboardingUrl = decoded['onboardingUrl']?.toString();
      final baseErr = decoded['error']?.toString() ?? 'Erreur Stripe Connect (HTTP ${response.statusCode})';
      if (onboardingUrl != null && onboardingUrl.isNotEmpty) {
        throw Exception('$baseErr\nLien : $onboardingUrl');
      }
      throw Exception(baseErr);
    }
    return decoded;
  }

  static Future<StripeConnectLinkResult> createAndLink({
    required String entityType,
    required String entityId,
    String? email,
    String? name,
  }) async {
    final data = await _postAction({
      'action': 'create_and_link',
      'entityType': entityType,
      'entityId': entityId,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
    });
    return StripeConnectLinkResult(
      accountId: data['accountId']?.toString() ?? '',
      created: data['created'] == true,
      onboardingUrl: data['onboardingUrl']?.toString() ?? '',
      expiresAt: (data['expiresAt'] as num?)?.toInt(),
    );
  }

  static Future<StripeConnectLinkResult> createOnboardingLink({
    required String accountId,
  }) async {
    final data = await _postAction({
      'action': 'create_onboarding_link',
      'accountId': accountId.trim(),
    });
    return StripeConnectLinkResult(
      accountId: data['accountId']?.toString() ?? accountId.trim(),
      created: false,
      onboardingUrl: data['onboardingUrl']?.toString() ?? '',
      expiresAt: (data['expiresAt'] as num?)?.toInt(),
    );
  }

  static Future<StripeConnectStatus> getAccountStatus({
    required String accountId,
  }) async {
    final data = await _postAction({
      'action': 'get_status',
      'accountId': accountId.trim(),
    });
    final dueRaw = data['currentlyDue'];
    final List<String> currentlyDue = dueRaw is List
        ? dueRaw.map((e) => e.toString()).toList()
        : const [];

    return StripeConnectStatus(
      connectedToPlatform: data['connectedToPlatform'] == true,
      accountId: data['accountId']?.toString() ?? accountId.trim(),
      type: data['type']?.toString(),
      email: data['email']?.toString(),
      detailsSubmitted: data['detailsSubmitted'] == true,
      chargesEnabled: data['chargesEnabled'] == true,
      payoutsEnabled: data['payoutsEnabled'] == true,
      transfersStatus: data['transfersStatus']?.toString() ?? 'inactive',
      cardPaymentsStatus: data['cardPaymentsStatus']?.toString() ?? 'inactive',
      currentlyDue: currentlyDue,
      error: data['error']?.toString(),
    );
  }

  static Future<StripeConnectEmailResult> sendOnboardingEmail({
    required String email,
    required String entityType,
    required String entityId,
    String? partnerName,
  }) async {
    final data = await _postAction({
      'action': 'send_onboarding_email',
      'email': email.trim(),
      'entityType': entityType,
      'entityId': entityId,
      if (partnerName != null && partnerName.trim().isNotEmpty) 'partnerName': partnerName.trim(),
    });
    return StripeConnectEmailResult(
      to: data['to']?.toString() ?? email.trim(),
      accountId: data['accountId']?.toString() ?? '',
      onboardingUrl: data['onboardingUrl']?.toString() ?? '',
    );
  }

  static Future<String?> findRestaurantOwnerEmail(String restaurantId) async {
    if (restaurantId.trim().isEmpty) return null;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('restaurantId', isEqualTo: restaurantId.trim())
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final email = snap.docs.first.data()['email']?.toString().trim();
        if (email != null && email.isNotEmpty) return email;
      }
    } catch (_) {
      // Best-effort lookup only
    }
    return null;
  }
}
