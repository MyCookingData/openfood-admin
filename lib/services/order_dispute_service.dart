import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class OrderFinancialState {
  final String orderId;
  final int orderStatus;
  final double orderTotalEur;
  final double foodAmountEur;
  final double deliveryFeeEur;
  final bool hasLivePaymentIntent;
  final String piStatus;
  final bool hasLegacyTransferData;
  final double amountReceivedEur;
  final double amountRefundedEur;
  final double refundableRemainingEur;
  final bool disputed;
  final bool payoutHold;
  final String payoutHoldReason;
  final double restaurantDefaultEur;
  final bool restaurantPaid;
  final bool restaurantHasStripeAccount;
  final String? restaurantStripeAccountId;
  final String? restaurantStripeTransferId;
  final double restaurantTransferredEur;
  final double restaurantReversedEur;
  final double restaurantReversibleRemainingEur;
  final String? restaurantTransferStatus;
  final double driverDefaultEur;
  final bool driverPaid;
  final String? driverStripeTransferId;
  final double driverTransferredEur;
  final double driverReversedEur;
  final double driverReversibleRemainingEur;
  final String? driverTransferStatus;
  final double platformCommissionPercent;

  const OrderFinancialState({
    required this.orderId,
    required this.orderStatus,
    required this.orderTotalEur,
    required this.foodAmountEur,
    required this.deliveryFeeEur,
    required this.hasLivePaymentIntent,
    required this.piStatus,
    required this.hasLegacyTransferData,
    required this.amountReceivedEur,
    required this.amountRefundedEur,
    required this.refundableRemainingEur,
    required this.disputed,
    required this.payoutHold,
    required this.payoutHoldReason,
    required this.restaurantDefaultEur,
    required this.restaurantPaid,
    required this.restaurantHasStripeAccount,
    this.restaurantStripeAccountId,
    this.restaurantStripeTransferId,
    required this.restaurantTransferredEur,
    required this.restaurantReversedEur,
    required this.restaurantReversibleRemainingEur,
    this.restaurantTransferStatus,
    required this.driverDefaultEur,
    required this.driverPaid,
    this.driverStripeTransferId,
    required this.driverTransferredEur,
    required this.driverReversedEur,
    required this.driverReversibleRemainingEur,
    this.driverTransferStatus,
    required this.platformCommissionPercent,
  });

  double get suggestedAdjustedRestaurantEur {
    final netFood = (foodAmountEur - amountRefundedEur).clamp(0.0, foodAmountEur);
    final pct = (100.0 - platformCommissionPercent).clamp(0.0, 100.0) / 100.0;
    final raw = (netFood * pct * 100).round() / 100.0;
    final maxCap = (amountReceivedEur - amountRefundedEur - (driverTransferredEur - driverReversedEur))
        .clamp(0.0, amountReceivedEur);
    final safeMax = (maxCap * 100).floor() / 100.0;
    return raw > safeMax ? safeMax : raw;
  }

  factory OrderFinancialState.fromJson(Map<String, dynamic> d) {
    double toD(dynamic v) => (v as num?)?.toDouble() ?? 0.0;
    return OrderFinancialState(
      orderId: d['orderId']?.toString() ?? '',
      orderStatus: (d['orderStatus'] as num?)?.toInt() ?? 0,
      orderTotalEur: toD(d['orderTotalEur']),
      foodAmountEur: toD(d['foodAmountEur']),
      deliveryFeeEur: toD(d['deliveryFeeEur']),
      hasLivePaymentIntent: d['hasLivePaymentIntent'] == true,
      piStatus: d['piStatus']?.toString() ?? 'none',
      hasLegacyTransferData: d['hasLegacyTransferData'] == true,
      amountReceivedEur: toD(d['amountReceivedEur']),
      amountRefundedEur: toD(d['amountRefundedEur']),
      refundableRemainingEur: toD(d['refundableRemainingEur']),
      disputed: d['disputed'] == true,
      payoutHold: d['payoutHold'] == true,
      payoutHoldReason: d['payoutHoldReason']?.toString() ?? '',
      restaurantDefaultEur: toD(d['restaurantDefaultEur']),
      restaurantPaid: d['restaurantPaid'] == true,
      restaurantHasStripeAccount: d['restaurantHasStripeAccount'] == true,
      restaurantStripeAccountId: d['restaurantStripeAccountId']?.toString(),
      restaurantStripeTransferId: d['restaurantStripeTransferId']?.toString(),
      restaurantTransferredEur: toD(d['restaurantTransferredEur']),
      restaurantReversedEur: toD(d['restaurantReversedEur']),
      restaurantReversibleRemainingEur: toD(d['restaurantReversibleRemainingEur']),
      restaurantTransferStatus: d['restaurantTransferStatus']?.toString(),
      driverDefaultEur: toD(d['driverDefaultEur']),
      driverPaid: d['driverPaid'] == true,
      driverStripeTransferId: d['driverStripeTransferId']?.toString(),
      driverTransferredEur: toD(d['driverTransferredEur']),
      driverReversedEur: toD(d['driverReversedEur']),
      driverReversibleRemainingEur: toD(d['driverReversibleRemainingEur']),
      driverTransferStatus: d['driverTransferStatus']?.toString(),
      platformCommissionPercent: toD(d['platformCommissionPercent']),
    );
  }
}

class OrderDisputeService {
  static const String _endpoint = 'https://openfood.fr/api/manage_order_dispute.php';

  static Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Administrateur non authentifié.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) throw Exception('Jeton Firebase indisponible.');

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
            'X-Firebase-Token': idToken,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw Exception('Réponse serveur invalide (HTTP ${response.statusCode}).');
    }
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Format de réponse inattendu (HTTP ${response.statusCode}).');
    }
    if (response.statusCode != 200 || decoded['success'] != true) {
      throw Exception(decoded['error']?.toString() ?? 'Erreur serveur (HTTP ${response.statusCode}).');
    }
    return decoded;
  }

  static Future<OrderFinancialState> getFinancialState(String orderId) async {
    final data = await _post({'action': 'get_financial_state', 'orderId': orderId});
    return OrderFinancialState.fromJson(data);
  }

  static Future<void> setHold({
    required String orderId,
    required bool hold,
    required String reason,
  }) async {
    await _post({
      'action': 'set_hold',
      'orderId': orderId,
      'hold': hold,
      'reason': reason,
    });
  }

  static Future<Map<String, dynamic>> refundCustomer({
    required String orderId,
    required double amountEur,
    required String reason,
    required String note,
    required bool holdRestaurantPayout,
  }) async {
    return _post({
      'action': 'refund_customer',
      'orderId': orderId,
      'amountEur': amountEur,
      'reason': reason,
      'note': note,
      'holdRestaurantPayout': holdRestaurantPayout,
    });
  }

  static Future<Map<String, dynamic>> transferRestaurantAdjusted({
    required String orderId,
    required double amountEur,
    required String note,
  }) async {
    return _post({
      'action': 'transfer_restaurant_adjusted',
      'orderId': orderId,
      'amountEur': amountEur,
      'note': note,
    });
  }

  static Future<Map<String, dynamic>> reverseTransfer({
    required String orderId,
    required String target,
    required double amountEur,
    required String note,
  }) async {
    return _post({
      'action': 'reverse_transfer',
      'orderId': orderId,
      'target': target,
      'amountEur': amountEur,
      'note': note,
    });
  }
}
