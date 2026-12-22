import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class BrevoListStat {
  final int? id;
  final String name;
  final int? totalSubscribers;
  final bool exists;

  const BrevoListStat({
    required this.id,
    required this.name,
    required this.totalSubscribers,
    required this.exists,
  });

  factory BrevoListStat.fromJson(Map<String, dynamic> d, String fallbackName) {
    return BrevoListStat(
      id: (d['id'] as num?)?.toInt(),
      name: (d['name']?.toString().trim().isNotEmpty == true)
          ? d['name'].toString()
          : fallbackName,
      totalSubscribers: (d['totalSubscribers'] as num?)?.toInt(),
      exists: d['exists'] == true,
    );
  }
}

class BrevoAccountInfo {
  final String email;
  final String firstName;
  final String lastName;
  final String companyName;
  final int? emailCredits;
  final int? smsCredits;

  const BrevoAccountInfo({
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.companyName,
    this.emailCredits,
    this.smsCredits,
  });

  factory BrevoAccountInfo.fromJson(Map<String, dynamic> d) {
    return BrevoAccountInfo(
      email: d['email']?.toString() ?? '',
      firstName: d['firstName']?.toString() ?? '',
      lastName: d['lastName']?.toString() ?? '',
      companyName: d['companyName']?.toString() ?? '',
      emailCredits: (d['emailCredits'] as num?)?.toInt(),
      smsCredits: (d['smsCredits'] as num?)?.toInt(),
    );
  }
}

class BrevoSyncSummary {
  final String segment;
  final int customersTargeted;
  final int restaurantsTargeted;
  final int driversTargeted;
  final int totalTargeted;
  final int syncedCount;
  final int failedCount;
  final int retriedWithoutSms;
  final List<String> errors;

  const BrevoSyncSummary({
    required this.segment,
    required this.customersTargeted,
    required this.restaurantsTargeted,
    required this.driversTargeted,
    required this.totalTargeted,
    required this.syncedCount,
    required this.failedCount,
    required this.retriedWithoutSms,
    required this.errors,
  });

  factory BrevoSyncSummary.fromJson(Map<String, dynamic> d) {
    final rawErrs = d['errors'];
    return BrevoSyncSummary(
      segment: d['segment']?.toString() ?? 'all',
      customersTargeted: (d['customersTargeted'] as num?)?.toInt() ?? 0,
      restaurantsTargeted: (d['restaurantsTargeted'] as num?)?.toInt() ?? 0,
      driversTargeted: (d['driversTargeted'] as num?)?.toInt() ?? 0,
      totalTargeted: (d['totalTargeted'] as num?)?.toInt() ?? 0,
      syncedCount: (d['syncedCount'] as num?)?.toInt() ?? 0,
      failedCount: (d['failedCount'] as num?)?.toInt() ?? 0,
      retriedWithoutSms: (d['retriedWithoutSms'] as num?)?.toInt() ?? 0,
      errors: rawErrs is List ? rawErrs.map((e) => e.toString()).toList() : const [],
    );
  }
}

class BrevoStatus {
  final bool hasApiKey;
  final String maskedApiKey;
  final bool enabled;
  final bool transactionalEmailEnabled;
  final bool eventsEnabled;
  final bool crmSyncEnabled;
  final bool smsEnabled;
  final String senderName;
  final String senderEmail;
  final String replyToEmail;
  final String smsSender;
  final bool accountConnected;
  final BrevoAccountInfo? account;
  final String? accountError;
  final Map<String, BrevoListStat> listStats;
  final String lastSyncAt;
  final BrevoSyncSummary? lastSyncSummary;
  final String updatedAt;

  const BrevoStatus({
    required this.hasApiKey,
    required this.maskedApiKey,
    required this.enabled,
    required this.transactionalEmailEnabled,
    required this.eventsEnabled,
    required this.crmSyncEnabled,
    required this.smsEnabled,
    required this.senderName,
    required this.senderEmail,
    required this.replyToEmail,
    required this.smsSender,
    required this.accountConnected,
    this.account,
    this.accountError,
    required this.listStats,
    required this.lastSyncAt,
    this.lastSyncSummary,
    required this.updatedAt,
  });

  factory BrevoStatus.fromJson(Map<String, dynamic> d) {
    final rawLists = d['listStats'] is Map ? Map<String, dynamic>.from(d['listStats'] as Map) : <String, dynamic>{};
    BrevoListStat parseList(String key, String fallback) {
      final entry = rawLists[key];
      if (entry is Map) {
        return BrevoListStat.fromJson(Map<String, dynamic>.from(entry), fallback);
      }
      return BrevoListStat(id: null, name: fallback, totalSubscribers: null, exists: false);
    }

    final rawSummary = d['lastSyncSummary'];
    final summary = (rawSummary is Map && rawSummary.isNotEmpty)
        ? BrevoSyncSummary.fromJson(Map<String, dynamic>.from(rawSummary))
        : null;

    final rawAcct = d['account'];
    final account = rawAcct is Map ? BrevoAccountInfo.fromJson(Map<String, dynamic>.from(rawAcct)) : null;

    return BrevoStatus(
      hasApiKey: d['hasApiKey'] == true,
      maskedApiKey: d['maskedApiKey']?.toString() ?? '',
      enabled: d['enabled'] == true,
      transactionalEmailEnabled: d['transactionalEmailEnabled'] == true,
      eventsEnabled: d['eventsEnabled'] != false,
      crmSyncEnabled: d['crmSyncEnabled'] == true,
      smsEnabled: d['smsEnabled'] == true,
      senderName: d['senderName']?.toString() ?? 'OpenFood',
      senderEmail: d['senderEmail']?.toString() ?? 'noreply@openfood.fr',
      replyToEmail: d['replyToEmail']?.toString() ?? 'contact@openfood.fr',
      smsSender: d['smsSender']?.toString() ?? 'OpenFood',
      accountConnected: d['accountConnected'] == true,
      account: account,
      accountError: d['accountError']?.toString(),
      listStats: {
        'customers': parseList('customers', 'OpenFood — Clients'),
        'restaurants': parseList('restaurants', 'OpenFood — Restaurants'),
        'drivers': parseList('drivers', 'OpenFood — Livreurs'),
      },
      lastSyncAt: d['lastSyncAt']?.toString() ?? '',
      lastSyncSummary: summary,
      updatedAt: d['updatedAt']?.toString() ?? '',
    );
  }
}

class BrevoSyncResult {
  final String lastSyncAt;
  final BrevoSyncSummary summary;
  final Map<String, BrevoListStat> listStats;

  const BrevoSyncResult({
    required this.lastSyncAt,
    required this.summary,
    required this.listStats,
  });
}

class BrevoSmsResult {
  final bool success;
  final int sentCount;
  final int failedCount;
  final double? remainingCredits;
  final String? error;

  const BrevoSmsResult({
    required this.success,
    this.sentCount = 0,
    this.failedCount = 0,
    this.remainingCredits,
    this.error,
  });
}

/// Client Admin pour l'API OVH ↔ Brevo v3 (la clé API ne transite jamais vers Firestore client).
class BrevoService {
  static const String _endpoint = 'https://openfood.fr/api/brevo_admin.php';

  static Future<Map<String, dynamic>> _postAction(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('Session administrateur expirée. Veuillez vous reconnecter.');
    }

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'X-Firebase-Token': token,
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);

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
      throw Exception(decoded['error']?.toString() ?? 'Erreur Brevo (HTTP ${response.statusCode}).');
    }
    return decoded;
  }

  static Future<BrevoStatus> getStatus() async {
    final data = await _postAction({'action': 'get_status'});
    return BrevoStatus.fromJson(data);
  }

  static Future<BrevoStatus> saveConfig({
    String? apiKey,
    bool? enabled,
    bool? transactionalEmailEnabled,
    bool? eventsEnabled,
    bool? crmSyncEnabled,
    bool? smsEnabled,
    String? senderName,
    String? senderEmail,
    String? replyToEmail,
    String? smsSender,
  }) async {
    final payload = <String, dynamic>{
      'action': 'save_config',
      if (apiKey != null && apiKey.trim().isNotEmpty) 'apiKey': apiKey.trim(),
      'enabled': ?enabled,
      'transactionalEmailEnabled': ?transactionalEmailEnabled,
      'eventsEnabled': ?eventsEnabled,
      'crmSyncEnabled': ?crmSyncEnabled,
      'smsEnabled': ?smsEnabled,
      if (senderName != null) 'senderName': senderName.trim(),
      if (senderEmail != null) 'senderEmail': senderEmail.trim(),
      if (replyToEmail != null) 'replyToEmail': replyToEmail.trim(),
      if (smsSender != null) 'smsSender': smsSender.trim(),
    };
    final data = await _postAction(payload, timeout: const Duration(seconds: 40));
    return BrevoStatus.fromJson(data);
  }

  static Future<BrevoStatus> clearApiKey() async {
    final data = await _postAction({
      'action': 'save_config',
      'clearApiKey': true,
    });
    return BrevoStatus.fromJson(data);
  }

  static Future<String> sendTestEmail(String toEmail) async {
    final data = await _postAction({
      'action': 'send_test_email',
      'toEmail': toEmail.trim(),
    });
    return data['messageId']?.toString() ?? '';
  }

  static Future<BrevoSmsResult> sendSms({
    required String toPhone,
    required String message,
    String tag = 'openfood_admin',
    bool forceTest = false,
  }) async {
    try {
      final data = await _postAction({
        'action': 'send_sms',
        'toPhone': toPhone.trim(),
        'message': message.trim(),
        'tag': tag,
        'forceTest': forceTest,
      });
      return BrevoSmsResult(
        success: true,
        sentCount: (data['sentCount'] as num?)?.toInt() ?? 0,
        failedCount: (data['failedCount'] as num?)?.toInt() ?? 0,
        remainingCredits: (data['remainingCredits'] as num?)?.toDouble(),
      );
    } catch (e) {
      return BrevoSmsResult(
        success: false,
        error: e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  static Future<BrevoSyncResult> syncContacts({String segment = 'all'}) async {
    final data = await _postAction(
      {
        'action': 'sync_contacts',
        'segment': segment,
      },
      timeout: const Duration(seconds: 90),
    );
    final rawLists = data['listStats'] is Map ? Map<String, dynamic>.from(data['listStats'] as Map) : <String, dynamic>{};
    BrevoListStat parseList(String key, String fallback) {
      final entry = rawLists[key];
      if (entry is Map) {
        return BrevoListStat.fromJson(Map<String, dynamic>.from(entry), fallback);
      }
      return BrevoListStat(id: null, name: fallback, totalSubscribers: null, exists: false);
    }

    return BrevoSyncResult(
      lastSyncAt: data['lastSyncAt']?.toString() ?? '',
      summary: BrevoSyncSummary.fromJson(
        data['summary'] is Map ? Map<String, dynamic>.from(data['summary'] as Map) : <String, dynamic>{},
      ),
      listStats: {
        'customers': parseList('customers', 'OpenFood — Clients'),
        'restaurants': parseList('restaurants', 'OpenFood — Restaurants'),
        'drivers': parseList('drivers', 'OpenFood — Livreurs'),
      },
    );
  }

  static Future<Map<String, dynamic>> runWeeklyRestaurantInvoices({
    bool forceSend = false,
    bool previewOnly = false,
  }) async {
    return _postAction(
      {
        'action': 'run_weekly_restaurant_invoices',
        'forceSend': forceSend,
        'previewOnly': previewOnly,
      },
      timeout: const Duration(seconds: 90),
    );
  }

  static Future<Map<String, dynamic>> runWeeklyDriverRecaps({
    bool forceSend = false,
    bool previewOnly = false,
  }) async {
    return _postAction(
      {
        'action': 'run_weekly_driver_recaps',
        'forceSend': forceSend,
        'previewOnly': previewOnly,
      },
      timeout: const Duration(seconds: 90),
    );
  }
}
