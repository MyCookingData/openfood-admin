import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/csv_downloader.dart';
import '../../../widgets/glass_container.dart';
import '../../../widgets/stripe_connect_onboarding_panel.dart';

enum _QuickPeriod { day, week, month, lastMonth, all, custom }

enum _PaymentFilter { all, unpaid, paid }

enum _RecapView { byDriver, byPeriod, byOrder }

/// Admin tab summarizing driver delivery activity, payouts due, paid/unpaid tracking,
/// breakdown by driver / day / week / month / order, and CSV exports.
class DriverPayoutsTab extends StatefulWidget {
  const DriverPayoutsTab({super.key});

  @override
  State<DriverPayoutsTab> createState() => _DriverPayoutsTabState();
}

class _DriverPayoutsTabState extends State<DriverPayoutsTab> {
  late final Stream<QuerySnapshot> _ordersStream;
  late final Stream<QuerySnapshot> _usersStream;

  _QuickPeriod _quickPeriod = _QuickPeriod.month;
  DateTime _anchorDate = DateTime.now();
  DateTimeRange? _customRange;
  String? _selectedDriverId;
  _PaymentFilter _paymentFilter = _PaymentFilter.all;
  _RecapView _activeView = _RecapView.byDriver;
  PayoutPeriodGranularity _periodGranularity = PayoutPeriodGranularity.day;
  bool _isBatchUpdating = false;

  @override
  void initState() {
    super.initState();
    _ordersStream = FirebaseFirestore.instance.collection('orders').snapshots();
    _usersStream = FirebaseFirestore.instance.collection('users').snapshots();
  }

  String _pad2(int n) => n.toString().padLeft(2, '0');

  String _formatDate(DateTime d) => '${_pad2(d.day)}/${_pad2(d.month)}/${d.year}';

  String _formatDateTime(DateTime d) =>
      '${_pad2(d.day)}/${_pad2(d.month)}/${d.year} ${_pad2(d.hour)}:${_pad2(d.minute)}';

  String _formatEuro(double amount) => '${amount.toStringAsFixed(2).replaceAll('.', ',')} €';

  DateTimeRange? _computeActiveDateRange() {
    final now = DateTime.now();
    switch (_quickPeriod) {
      case _QuickPeriod.day:
        return DateTimeRange(
          start: DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day),
          end: DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day, 23, 59, 59, 999),
        );
      case _QuickPeriod.week:
        final monday = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day - (_anchorDate.weekday - 1));
        final sunday = monday.add(const Duration(days: 6));
        return DateTimeRange(
          start: monday,
          end: DateTime(sunday.year, sunday.month, sunday.day, 23, 59, 59, 999),
        );
      case _QuickPeriod.month:
        final start = DateTime(_anchorDate.year, _anchorDate.month, 1);
        final lastDay = DateTime(_anchorDate.year, _anchorDate.month + 1, 0);
        return DateTimeRange(
          start: start,
          end: DateTime(lastDay.year, lastDay.month, lastDay.day, 23, 59, 59, 999),
        );
      case _QuickPeriod.lastMonth:
        final start = DateTime(now.year, now.month - 1, 1);
        final lastDay = DateTime(now.year, now.month, 0);
        return DateTimeRange(
          start: start,
          end: DateTime(lastDay.year, lastDay.month, lastDay.day, 23, 59, 59, 999),
        );
      case _QuickPeriod.all:
        return null;
      case _QuickPeriod.custom:
        if (_customRange == null) return null;
        return DateTimeRange(
          start: DateTime(_customRange!.start.year, _customRange!.start.month, _customRange!.start.day),
          end: DateTime(
            _customRange!.end.year,
            _customRange!.end.month,
            _customRange!.end.day,
            23,
            59,
            59,
            999,
          ),
        );
    }
  }

  String _periodDisplayLabel(DateTimeRange? range) {
    switch (_quickPeriod) {
      case _QuickPeriod.day:
        return _formatDate(_anchorDate);
      case _QuickPeriod.week:
        final monday = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day - (_anchorDate.weekday - 1));
        final sunday = monday.add(const Duration(days: 6));
        return 'Sem. ${_pad2(monday.day)}/${_pad2(monday.month)} – ${_formatDate(sunday)}';
      case _QuickPeriod.month:
        return '${DriverPayoutHelper.frenchMonthNames[_anchorDate.month - 1]} ${_anchorDate.year}';
      case _QuickPeriod.lastMonth:
        final prev = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
        return '${DriverPayoutHelper.frenchMonthNames[prev.month - 1]} ${prev.year}';
      case _QuickPeriod.all:
        return 'Depuis le début';
      case _QuickPeriod.custom:
        if (range == null) return 'Plage personnalisée';
        return '${_formatDate(range.start)} – ${_formatDate(range.end)}';
    }
  }

  String _periodFileSlug() {
    switch (_quickPeriod) {
      case _QuickPeriod.day:
        return '${_anchorDate.year}-${_pad2(_anchorDate.month)}-${_pad2(_anchorDate.day)}';
      case _QuickPeriod.week:
        final monday = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day - (_anchorDate.weekday - 1));
        return 'semaine_${monday.year}-${_pad2(monday.month)}-${_pad2(monday.day)}';
      case _QuickPeriod.month:
        return '${_anchorDate.year}-${_pad2(_anchorDate.month)}';
      case _QuickPeriod.lastMonth:
        final prev = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
        return '${prev.year}-${_pad2(prev.month)}';
      case _QuickPeriod.all:
        return 'complet';
      case _QuickPeriod.custom:
        if (_customRange == null) return 'personnalise';
        return '${_customRange!.start.year}${_pad2(_customRange!.start.month)}${_pad2(_customRange!.start.day)}_'
            '${_customRange!.end.year}${_pad2(_customRange!.end.month)}${_pad2(_customRange!.end.day)}';
    }
  }

  void _stepAnchor(int direction) {
    setState(() {
      switch (_quickPeriod) {
        case _QuickPeriod.day:
          _anchorDate = _anchorDate.add(Duration(days: direction));
        case _QuickPeriod.week:
          _anchorDate = _anchorDate.add(Duration(days: 7 * direction));
        case _QuickPeriod.month:
          _anchorDate = DateTime(_anchorDate.year, _anchorDate.month + direction, 1);
        case _QuickPeriod.lastMonth:
        case _QuickPeriod.all:
        case _QuickPeriod.custom:
          break;
      }
    });
  }

  bool get _canStepAnchor =>
      _quickPeriod == _QuickPeriod.day ||
      _quickPeriod == _QuickPeriod.week ||
      _quickPeriod == _QuickPeriod.month;

  Future<void> _pickCustomRange() async {
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: _customRange ?? _computeActiveDateRange(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.emeraldGreen,
              onPrimary: Colors.white,
              surface: AppTheme.darkBackground,
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (range != null && mounted) {
      setState(() {
        _customRange = range;
        _quickPeriod = _QuickPeriod.custom;
      });
    }
  }

  bool _matchesPaymentFilter(OrderModel order) {
    switch (_paymentFilter) {
      case _PaymentFilter.all:
        return true;
      case _PaymentFilter.unpaid:
        return !order.driverPaid;
      case _PaymentFilter.paid:
        return order.driverPaid;
    }
  }

  Future<void> _exportCsv(String fileName, String csvContent) async {
    try {
      final downloaded = await downloadCsvFile(fileName, csvContent);
      if (!downloaded) {
        await Clipboard.setData(ClipboardData(text: csvContent));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              downloaded
                  ? 'Export CSV téléchargé ($fileName)'
                  : 'CSV copié dans le presse-papiers ($fileName)',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur lors de l\'export CSV : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _markDriverOrdersPaid(BuildContext context, DriverSummaryRow row) async {
    final unpaidOrders = row.deliveredOrders.where((o) => !o.driverPaid).toList();
    if (unpaidOrders.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Confirmer le règlement livreur', style: TextStyle(color: Colors.white)),
        content: Text(
          'Marquer ${unpaidOrders.length} course(s) comme payée(s) pour ${row.driverName} '
          '(${_formatEuro(row.unpaidAmount)}) ?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Marquer soldé', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isBatchUpdating = true);
    try {
      const int chunkSize = 400;
      for (int i = 0; i < unpaidOrders.length; i += chunkSize) {
        final batch = FirebaseFirestore.instance.batch();
        final chunk = unpaidOrders.sublist(i, math.min(i + chunkSize, unpaidOrders.length));
        for (final order in chunk) {
          final ref = FirebaseFirestore.instance.collection('orders').doc(order.id);
          batch.update(ref, {
            'driverPaid': true,
            'driverPaidAt': FieldValue.serverTimestamp(),
            'driverPayout': DriverPayoutHelper.resolveOrderPayout(order),
          });
        }
        await batch.commit();
      }
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('${unpaidOrders.length} course(s) marquée(s) comme payée(s) pour ${row.driverName}.'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('Erreur lors de la mise à jour : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isBatchUpdating = false);
    }
  }

  Future<void> _toggleOrderPaid(OrderModel order, bool markPaid) async {
    try {
      await FirebaseFirestore.instance.collection('orders').doc(order.id).update({
        'driverPaid': markPaid,
        'driverPaidAt': markPaid ? FieldValue.serverTimestamp() : null,
        if (markPaid) 'driverPayout': DriverPayoutHelper.resolveOrderPayout(order),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(markPaid ? 'Course marquée comme payée.' : 'Règlement annulé (remis À payer).'),
            backgroundColor: markPaid ? AppTheme.emeraldGreen : Colors.orangeAccent,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _showEditPayoutDialog(
    BuildContext context,
    OrderModel order,
    String driverDisplayName,
  ) async {
    final formulaPayout = DriverPayoutHelper.calculatePayout(order.deliveryFee);
    final defaultDetail = order.deliveryFee != null
        ? '100 % des frais de livraison'
        : 'repli ancien : frais de livraison non enregistrés';
    final currentPayout = DriverPayoutHelper.resolveOrderPayout(order);
    final controller = TextEditingController(text: currentPayout.toStringAsFixed(2));
    final shortId = order.id.length > 6 ? order.id.substring(0, 6).toUpperCase() : order.id.toUpperCase();

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: Text('Ajuster le dû livreur (#$shortId)', style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$driverDisplayName • ${order.restaurantName}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 6),
            Text(
              'Barème par défaut : ${_formatEuro(formulaPayout)} ($defaultDetail)',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Montant dû au livreur (€)',
                labelStyle: TextStyle(color: Colors.white70),
                suffixText: '€',
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              ),
            ),
          ],
        ),
        actions: [
          if (order.driverPayout != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'reset'),
              child: const Text('Formule auto', style: TextStyle(color: Colors.orangeAccent)),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Annuler')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Enregistrer', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    final rawInput = controller.text.trim().replaceAll(',', '.');
    controller.dispose();
    if (action == null) return;

    try {
      if (action == 'reset') {
        await FirebaseFirestore.instance.collection('orders').doc(order.id).update({
          'driverPayout': FieldValue.delete(),
        });
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(content: Text('Montant réinitialisé sur la formule par défaut.'), backgroundColor: AppTheme.emeraldGreen),
          );
        }
        return;
      }

      final parsed = double.tryParse(rawInput);
      if (parsed == null || parsed < 0) {
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(content: Text('Veuillez saisir un montant valide (>= 0).'), backgroundColor: Colors.redAccent),
          );
        }
        return;
      }

      await FirebaseFirestore.instance.collection('orders').doc(order.id).update({
        'driverPayout': DriverPayoutHelper.roundCurrency(parsed),
      });
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('Montant mis à jour : ${_formatEuro(DriverPayoutHelper.roundCurrency(parsed))}'), backgroundColor: AppTheme.emeraldGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  String _shortStripeId(String stripeId) {
    final trimmed = stripeId.trim();
    if (trimmed.length <= 15) return trimmed;
    return '${trimmed.substring(0, 9)}…${trimmed.substring(trimmed.length - 4)}';
  }

  Future<void> _showEditDriverStripeDialog(
    BuildContext context, {
    required String driverId,
    required String driverName,
    String? currentStripeId,
    String? driverEmail,
  }) async {
    final controller = TextEditingController(text: currentStripeId ?? '');
    String? errorText;

    final savedValue = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.darkBackground,
          title: Text('Compte Stripe — $driverName', style: const TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Saisissez l\'ID de compte Stripe Connect du livreur (acct_...) ou créez et envoyez un lien d\'inscription Stripe Connect.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'ID Compte Stripe Connect (ex: acct_1Nxxxx)',
                      labelStyle: const TextStyle(color: Colors.white54),
                      errorText: errorText,
                      enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, value, _) {
                      return StripeConnectOnboardingPanel(
                        compact: true,
                        entityType: 'driver',
                        entityId: driverId,
                        partnerName: driverName,
                        initialEmail: driverEmail,
                        currentStripeAccountId: value.text.trim(),
                        onAccountLinked: (accountId) {
                          setDialogState(() => controller.text = accountId);
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Fermer')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
              onPressed: () {
                final val = controller.text.trim();
                if (val.isNotEmpty && !DriverPayoutHelper.isValidStripeAccountId(val)) {
                  setDialogState(() => errorText = 'Doit commencer par acct_ (ex: acct_1Nxxxx)');
                  return;
                }
                Navigator.pop(ctx, val);
              },
              child: const Text('Enregistrer', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    if (savedValue == null) return;

    try {
      await FirebaseFirestore.instance.collection('users').doc(driverId).update({
        'stripeAccountId': savedValue.isNotEmpty ? savedValue : null,
      });
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              savedValue.isNotEmpty
                  ? 'Compte Stripe enregistré pour $driverName ($savedValue).'
                  : 'Compte Stripe retiré pour $driverName.',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _showAllDriversStripeDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Comptes Stripe Connect — Livreurs', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 560,
          height: 420,
          child: StreamBuilder<QuerySnapshot>(
            stream: _usersStream,
            builder: (ctx, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
              }
              final drivers = snap.data!.docs
                  .map((d) {
                    final m = Map<String, dynamic>.from(d.data() as Map);
                    m['id'] = d.id;
                    return m;
                  })
                  .where((m) => (m['role'] ?? '').toString().toLowerCase() == 'livreur')
                  .toList()
                ..sort((a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo((b['name'] ?? '').toString().toLowerCase()));

              if (drivers.isEmpty) {
                return const Center(
                  child: Text('Aucun livreur enregistré.', style: TextStyle(color: Colors.white70)),
                );
              }

              return ListView.separated(
                itemCount: drivers.length,
                separatorBuilder: (_, _) => const Divider(color: Colors.white12),
                itemBuilder: (ctx, idx) {
                  final d = drivers[idx];
                  final uid = d['id'].toString();
                  final name = (d['name'] ?? '').toString().trim().isNotEmpty ? d['name'].toString().trim() : 'Livreur';
                  final contact = (d['phone'] ?? d['email'] ?? '').toString();
                  final stripeId = d['stripeAccountId']?.toString().trim() ?? '';
                  final isValid = DriverPayoutHelper.isValidStripeAccountId(stripeId);

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: (isValid ? AppTheme.emeraldGreen : Colors.orangeAccent).withValues(alpha: 0.2),
                      child: Icon(Icons.delivery_dining, color: isValid ? AppTheme.emeraldGreen : Colors.orangeAccent, size: 20),
                    ),
                    title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      isValid ? '$stripeId${contact.isNotEmpty ? ' • $contact' : ''}' : 'Stripe non configuré${contact.isNotEmpty ? ' • $contact' : ''}',
                      style: TextStyle(color: isValid ? AppTheme.emeraldGreen : Colors.white54, fontSize: 12),
                    ),
                    trailing: OutlinedButton.icon(
                      onPressed: () => _showEditDriverStripeDialog(
                        context,
                        driverId: uid,
                        driverName: name,
                        currentStripeId: stripeId,
                        driverEmail: d['email']?.toString(),
                      ),
                      icon: const Icon(Icons.edit, size: 15),
                      label: Text(isValid ? 'Modifier' : 'Configurer'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isValid ? Colors.white70 : Colors.orangeAccent,
                        side: BorderSide(color: isValid ? Colors.white24 : Colors.orangeAccent),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      ),
    );
  }

  Future<void> _payOrdersViaStripe(
    BuildContext context, {
    required String driverId,
    required String driverName,
    required String? stripeAccountId,
    required List<OrderModel> unpaidOrders,
  }) async {
    if (unpaidOrders.isEmpty) return;

    if (stripeAccountId == null || !DriverPayoutHelper.isValidStripeAccountId(stripeAccountId)) {
      await _showEditDriverStripeDialog(
        context,
        driverId: driverId,
        driverName: driverName,
        currentStripeId: stripeAccountId,
      );
      return;
    }

    double totalEur = 0.0;
    for (final order in unpaidOrders) {
      totalEur += DriverPayoutHelper.resolveOrderPayout(order);
    }
    totalEur = DriverPayoutHelper.roundCurrency(totalEur);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Confirmer le virement Stripe', style: TextStyle(color: Colors.white)),
        content: Text(
          'Envoyer un virement Stripe Connect de ${_formatEuro(totalEur)} à $driverName ?\n\n'
          'Compte destination : $stripeAccountId\n'
          'Nombre de course(s) : ${unpaidOrders.length}',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.payments_outlined, size: 17, color: Colors.white),
            label: const Text('Envoyer le virement', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isBatchUpdating = true);
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
      if (token == null || token.isEmpty) {
        throw Exception('Session expirée. Veuillez vous reconnecter.');
      }

      final response = await http.post(
        Uri.parse('https://openfood.fr/api/pay_driver_stripe.php'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'X-Firebase-Token': token,
        },
        body: jsonEncode({
          'driverId': driverId,
          'orderIds': unpaidOrders.map((o) => o.id).toList(),
        }),
      );

      final Map<String, dynamic> resData = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || resData['success'] != true) {
        throw Exception(resData['error'] ?? 'Erreur virement Stripe (Code ${response.statusCode})');
      }

      final transferId = resData['transferId']?.toString() ?? '';
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('Virement Stripe envoyé ($transferId) : ${_formatEuro(totalEur)} vers $stripeAccountId.'),
            backgroundColor: AppTheme.emeraldGreen,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent, duration: const Duration(seconds: 6)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBatchUpdating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 780;

        return StreamBuilder<QuerySnapshot>(
          stream: _usersStream,
          builder: (context, userSnap) {
            final Map<String, Map<String, dynamic>> usersById = {};
            if (userSnap.hasData) {
              for (final doc in userSnap.data!.docs) {
                usersById[doc.id] = Map<String, dynamic>.from(doc.data() as Map);
              }
            }

            return StreamBuilder<QuerySnapshot>(
              stream: _ordersStream,
              builder: (context, orderSnap) {
                final List<OrderModel> allOrders = [];
                if (orderSnap.hasData) {
                  for (final doc in orderSnap.data!.docs) {
                    try {
                      allOrders.add(OrderModel.fromFirestore(doc));
                    } catch (e) {
                      debugPrint('Erreur parsing commande ${doc.id}: $e');
                    }
                  }
                }

                // Known drivers = users with role 'livreur' union all driverIds seen on orders
                final Map<String, String> driverOptions = {};
                usersById.forEach((uid, data) {
                  final role = (data['role'] ?? '').toString().toLowerCase();
                  if (role == 'livreur') {
                    driverOptions[uid] = DriverPayoutHelper.resolveDriverName(
                      uid,
                      driverProfiles: usersById,
                    );
                  }
                });
                for (final o in allOrders) {
                  final dId = o.driverId?.trim() ?? '';
                  if (dId.isNotEmpty) {
                    driverOptions.putIfAbsent(
                      dId,
                      () => DriverPayoutHelper.resolveDriverName(
                        dId,
                        driverProfiles: usersById,
                        fallbackOrderName: o.driverName,
                      ),
                    );
                  }
                }
                final sortedDriverEntries = driverOptions.entries.toList()
                  ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

                final effectiveDriverId = (_selectedDriverId != null && driverOptions.containsKey(_selectedDriverId))
                    ? _selectedDriverId
                    : null;

                final activeRange = _computeActiveDateRange();
                final List<OrderModel> filteredOrders = allOrders.where((o) {
                  final dId = o.driverId?.trim() ?? '';
                  if (dId.isEmpty) return false;
                  if (effectiveDriverId != null && dId != effectiveDriverId) return false;
                  if (activeRange != null) {
                    final dt = DriverPayoutHelper.effectiveOrderDate(o);
                    if (dt.isBefore(activeRange.start) || dt.isAfter(activeRange.end)) return false;
                  }
                  if (o.status == 3 && !_matchesPaymentFilter(o)) return false;
                  return true;
                }).toList();

                final List<OrderModel> deliveredOrders =
                    filteredOrders.where(DriverPayoutHelper.isDeliveredForPayout).toList()
                      ..sort(
                        (a, b) => DriverPayoutHelper.effectiveOrderDate(b)
                            .compareTo(DriverPayoutHelper.effectiveOrderDate(a)),
                      );

                final List<DriverSummaryRow> driverRows = DriverPayoutHelper.buildDriverSummaries(
                  filteredOrders,
                  driverProfiles: usersById,
                ).where((r) => _paymentFilter == _PaymentFilter.all ? (r.deliveredOrdersCount > 0 || r.inProgressOrdersCount > 0) : r.deliveredOrdersCount > 0).toList();

                final List<PeriodSummaryRow> periodRows = DriverPayoutHelper.buildPeriodSummaries(
                  deliveredOrders,
                  granularity: _periodGranularity,
                );

                // KPI Totals
                double totalDue = 0.0;
                double totalPaid = 0.0;
                double totalVolume = 0.0;
                int paidCount = 0;
                int unpaidCount = 0;
                final Set<String> activeDrivers = {};
                for (final o in deliveredOrders) {
                  final payout = DriverPayoutHelper.resolveOrderPayout(o);
                  totalDue += payout;
                  totalVolume += o.totalAmount;
                  activeDrivers.add(o.driverId!.trim());
                  if (o.driverPaid) {
                    totalPaid += payout;
                    paidCount += 1;
                  } else {
                    unpaidCount += 1;
                  }
                }
                totalDue = DriverPayoutHelper.roundCurrency(totalDue);
                totalPaid = DriverPayoutHelper.roundCurrency(totalPaid);
                final totalUnpaid = DriverPayoutHelper.roundCurrency(totalDue - totalPaid);
                totalVolume = DriverPayoutHelper.roundCurrency(totalVolume);
                final avgPerOrder = deliveredOrders.isNotEmpty
                    ? DriverPayoutHelper.roundCurrency(totalDue / deliveredOrders.length)
                    : 0.0;

                return Padding(
                  padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(
                        isMobile: isMobile,
                        driverRows: driverRows,
                        deliveredOrders: deliveredOrders,
                        usersById: usersById,
                      ),
                      const SizedBox(height: 16),
                      if (orderSnap.hasError)
                        Center(
                          child: Text(
                            'Erreur Firestore (commandes) : ${orderSnap.error}',
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        )
                      else if (orderSnap.connectionState == ConnectionState.waiting && !orderSnap.hasData)
                        const Expanded(child: Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen)))
                      else
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildFiltersBar(
                                  activeRange: activeRange,
                                  sortedDriverEntries: sortedDriverEntries,
                                  effectiveDriverId: effectiveDriverId,
                                ),
                                const SizedBox(height: 16),
                                _buildKpisSection(
                                  screenWidth: constraints.maxWidth,
                                  totalDue: totalDue,
                                  totalUnpaid: totalUnpaid,
                                  totalPaid: totalPaid,
                                  avgPerOrder: avgPerOrder,
                                  deliveredCount: deliveredOrders.length,
                                  unpaidCount: unpaidCount,
                                  paidCount: paidCount,
                                  activeDriversCount: activeDrivers.length,
                                  totalVolume: totalVolume,
                                ),
                                const SizedBox(height: 16),
                                if (_isBatchUpdating)
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 12),
                                    child: LinearProgressIndicator(color: AppTheme.emeraldGreen),
                                  ),
                                _buildViewSelector(
                                  driversCount: driverRows.length,
                                  ordersCount: deliveredOrders.length,
                                ),
                                const SizedBox(height: 16),
                                if (_activeView == _RecapView.byDriver)
                                  _buildByDriverSection(driverRows, isMobile)
                                else if (_activeView == _RecapView.byPeriod)
                                  _buildByPeriodSection(periodRows, isMobile)
                                else
                                  _buildByOrderSection(
                                    deliveredOrders: deliveredOrders,
                                    usersById: usersById,
                                    totalDue: totalDue,
                                    totalUnpaid: totalUnpaid,
                                    isMobile: isMobile,
                                  ),
                                const SizedBox(height: 32),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildHeader({
    required bool isMobile,
    required List<DriverSummaryRow> driverRows,
    required List<OrderModel> deliveredOrders,
    required Map<String, Map<String, dynamic>> usersById,
  }) {
    final slug = _periodFileSlug();
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Activité & Paiements Livreurs',
                style: TextStyle(
                  fontSize: isMobile ? 22 : 30,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Barème : 100 % des frais de livraison / course (ajustable par commande)',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _showAllDriversStripeDialog(context),
                icon: const Icon(Icons.account_balance_wallet, size: 18),
                label: const Text('Comptes Stripe'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.lightBlueAccent,
                  side: const BorderSide(color: Colors.lightBlueAccent),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              OutlinedButton.icon(
                onPressed: driverRows.isEmpty
                    ? null
                    : () => _exportCsv(
                          'recap_livreurs_$slug.csv',
                          DriverPayoutHelper.generateDriversSummaryCsv(driverRows),
                        ),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('CSV Synthèse'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.emeraldGreen,
                  side: const BorderSide(color: AppTheme.emeraldGreen),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              ElevatedButton.icon(
                onPressed: deliveredOrders.isEmpty
                    ? null
                    : () => _exportCsv(
                          'detail_courses_livreurs_$slug.csv',
                          DriverPayoutHelper.generateOrdersCsv(
                            deliveredOrders,
                            driverProfiles: usersById,
                          ),
                        ),
                icon: const Icon(Icons.table_view, size: 18),
                label: const Text('CSV Détail'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFiltersBar({
    required DateTimeRange? activeRange,
    required List<MapEntry<String, String>> sortedDriverEntries,
    required String? effectiveDriverId,
  }) {
    Widget periodChip(_QuickPeriod period, String label) {
      final selected = _quickPeriod == period;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
        backgroundColor: Colors.white10,
        labelStyle: TextStyle(
          color: selected ? AppTheme.emeraldGreen : Colors.white70,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
        ),
        side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white12),
        onSelected: (_) {
          if (period == _QuickPeriod.custom) {
            _pickCustomRange();
          } else {
            setState(() {
              _quickPeriod = period;
              if (period == _QuickPeriod.day || period == _QuickPeriod.week || period == _QuickPeriod.month) {
                _anchorDate = DateTime.now();
              }
            });
          }
        },
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.calendar_month, color: AppTheme.emeraldGreen, size: 18),
              periodChip(_QuickPeriod.day, "Aujourd'hui"),
              periodChip(_QuickPeriod.week, 'Semaine'),
              periodChip(_QuickPeriod.month, 'Mois'),
              periodChip(_QuickPeriod.lastMonth, 'Mois dernier'),
              periodChip(_QuickPeriod.all, 'Tout'),
              periodChip(_QuickPeriod.custom, 'Plage...'),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_canStepAnchor)
                      IconButton(
                        icon: const Icon(Icons.chevron_left, color: Colors.white70, size: 20),
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: 'Période précédente',
                        onPressed: () => _stepAnchor(-1),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        _periodDisplayLabel(activeRange),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    if (_canStepAnchor)
                      IconButton(
                        icon: const Icon(Icons.chevron_right, color: Colors.white70, size: 20),
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: 'Période suivante',
                        onPressed: () => _stepAnchor(1),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String?>(
                    value: effectiveDriverId,
                    dropdownColor: AppTheme.lighterDarkBackground,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    icon: const Icon(Icons.arrow_drop_down, color: AppTheme.emeraldGreen),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Tous les livreurs'),
                      ),
                      ...sortedDriverEntries.map(
                        (e) => DropdownMenuItem<String?>(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      ),
                    ],
                    onChanged: (val) => setState(() => _selectedDriverId = val),
                  ),
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  _paymentChip(_PaymentFilter.all, 'Tous'),
                  _paymentChip(_PaymentFilter.unpaid, 'À payer'),
                  _paymentChip(_PaymentFilter.paid, 'Payés'),
                ],
              ),
              if (effectiveDriverId != null)
                TextButton.icon(
                  onPressed: () => setState(() => _selectedDriverId = null),
                  icon: const Icon(Icons.close, size: 16, color: Colors.orangeAccent),
                  label: const Text('Voir tous les livreurs', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _paymentChip(_PaymentFilter filter, String label) {
    final selected = _paymentFilter == filter;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: Colors.blueAccent.withValues(alpha: 0.25),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? Colors.lightBlueAccent : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      side: BorderSide(color: selected ? Colors.lightBlueAccent : Colors.white12),
      onSelected: (_) => setState(() => _paymentFilter = filter),
    );
  }

  Widget _buildKpisSection({
    required double screenWidth,
    required double totalDue,
    required double totalUnpaid,
    required double totalPaid,
    required double avgPerOrder,
    required int deliveredCount,
    required int unpaidCount,
    required int paidCount,
    required int activeDriversCount,
    required double totalVolume,
  }) {
    final kpi1 = _buildKpiCard(
      title: 'Montant Total Dû',
      value: _formatEuro(totalDue),
      subtitle: '$deliveredCount course(s) livrée(s)',
      icon: Icons.payments,
      color: AppTheme.emeraldGreen,
    );
    final kpi2 = _buildKpiCard(
      title: 'Reste à Payer',
      value: _formatEuro(totalUnpaid),
      subtitle: '$unpaidCount course(s) à régler',
      icon: Icons.pending_actions,
      color: Colors.orangeAccent,
    );
    final kpi3 = _buildKpiCard(
      title: 'Déjà Réglé',
      value: _formatEuro(totalPaid),
      subtitle: '$paidCount course(s) payée(s)',
      icon: Icons.check_circle_outline,
      color: Colors.blueAccent,
    );
    final kpi4 = _buildKpiCard(
      title: 'Moyenne / Course',
      value: _formatEuro(avgPerOrder),
      subtitle: '$activeDriversCount livreur(s) • CA ${_formatEuro(totalVolume)}',
      icon: Icons.delivery_dining,
      color: Colors.purpleAccent,
    );

    if (screenWidth < 640) {
      return Column(
        children: [
          kpi1,
          const SizedBox(height: 12),
          kpi2,
          const SizedBox(height: 12),
          kpi3,
          const SizedBox(height: 12),
          kpi4,
        ],
      );
    }
    if (screenWidth < 1100) {
      return Column(
        children: [
          Row(children: [Expanded(child: kpi1), const SizedBox(width: 12), Expanded(child: kpi2)]),
          const SizedBox(height: 12),
          Row(children: [Expanded(child: kpi3), const SizedBox(width: 12), Expanded(child: kpi4)]),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: kpi1),
        const SizedBox(width: 14),
        Expanded(child: kpi2),
        const SizedBox(width: 14),
        Expanded(child: kpi3),
        const SizedBox(width: 14),
        Expanded(child: kpi4),
      ],
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.white70, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(value, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewSelector({required int driversCount, required int ordersCount}) {
    Widget tabButton(_RecapView view, String label, IconData icon) {
      final selected = _activeView == view;
      return InkWell(
        onTap: () => setState(() => _activeView = view),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppTheme.emeraldGreen.withValues(alpha: 0.2) : Colors.white10,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppTheme.emeraldGreen : Colors.white12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: selected ? AppTheme.emeraldGreen : Colors.white60),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        tabButton(_RecapView.byDriver, 'Par Livreur ($driversCount)', Icons.people_outline),
        tabButton(_RecapView.byPeriod, 'Par Période (Jour / Sem. / Mois)', Icons.date_range),
        tabButton(_RecapView.byOrder, 'Par Commande ($ordersCount)', Icons.receipt_long),
      ],
    );
  }

  Widget _buildByDriverSection(List<DriverSummaryRow> rows, bool isMobile) {
    if (rows.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Aucune activité livreur livrée pour les filtres actuels.',
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    if (isMobile) {
      return Column(
        children: rows.map((row) {
          final hasValidStripe = DriverPayoutHelper.isValidStripeAccountId(row.stripeAccountId);
          final unpaidOrders = row.deliveredOrders.where((o) => !o.driverPaid).toList();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassContainer(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(row.driverName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                            if (row.driverPhone.isNotEmpty || row.vehicleType != null)
                              Text(
                                [if (row.driverPhone.isNotEmpty) row.driverPhone, if (row.vehicleType != null) row.vehicleType!].join(' • '),
                                style: const TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                      _statusPill(
                        row.unpaidOrdersCount > 0 ? 'À payer : ${_formatEuro(row.unpaidAmount)}' : 'Soldé',
                        row.unpaidOrdersCount > 0 ? Colors.orangeAccent : AppTheme.emeraldGreen,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => _showEditDriverStripeDialog(
                      context,
                      driverId: row.driverId,
                      driverName: row.driverName,
                      currentStripeId: row.stripeAccountId,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.payments_outlined,
                            size: 15,
                            color: hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            hasValidStripe
                                ? 'Stripe : ${_shortStripeId(row.stripeAccountId!)}'
                                : 'Configurer Stripe (acct_...)',
                            style: TextStyle(
                              color: hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.edit, size: 13, color: hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      Text('Courses : ${row.deliveredOrdersCount}${row.inProgressOrdersCount > 0 ? ' (+${row.inProgressOrdersCount} en cours)' : ''}',
                          style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      Text('CA livré : ${_formatEuro(row.totalOrderVolume)}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      Text('Total dû : ${_formatEuro(row.totalAmountDue)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      Text('Déjà payé : ${_formatEuro(row.paidAmount)}', style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          _selectedDriverId = row.driverId;
                          _activeView = _RecapView.byOrder;
                        }),
                        child: const Text('Détail'),
                      ),
                      if (row.unpaidOrdersCount > 0) ...[
                        OutlinedButton(
                          onPressed: _isBatchUpdating ? null : () => _markDriverOrdersPaid(context, row),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white70,
                            side: const BorderSide(color: Colors.white24),
                          ),
                          child: const Text('Soldé (manuel)'),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
                          onPressed: _isBatchUpdating
                              ? null
                              : () => _payOrdersViaStripe(
                                    context,
                                    driverId: row.driverId,
                                    driverName: row.driverName,
                                    stripeAccountId: row.stripeAccountId,
                                    unpaidOrders: unpaidOrders,
                                  ),
                          icon: const Icon(Icons.payments_outlined, size: 16, color: Colors.white),
                          label: Text(
                            hasValidStripe ? 'Payer via Stripe' : 'Configurer Stripe',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      );
    }

    int sumDelivered = 0;
    int sumInProgress = 0;
    double sumVolume = 0;
    double sumDue = 0;
    double sumPaid = 0;
    double sumUnpaid = 0;
    for (final r in rows) {
      sumDelivered += r.deliveredOrdersCount;
      sumInProgress += r.inProgressOrdersCount;
      sumVolume += r.totalOrderVolume;
      sumDue += r.totalAmountDue;
      sumPaid += r.paidAmount;
      sumUnpaid += r.unpaidAmount;
    }

    return _buildTableContainer(
      DataTable(
        headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
        dataRowMinHeight: 54,
        dataRowMaxHeight: 68,
        columns: const [
          DataColumn(label: Text('Livreur', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Courses', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
          DataColumn(label: Text('CA livré', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
          DataColumn(label: Text('Montant dû', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
          DataColumn(label: Text('Déjà payé', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
          DataColumn(label: Text('Reste à payer', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
          DataColumn(label: Text('Compte Stripe', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Actions', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
        ],
        rows: [
          ...rows.map((row) {
            final hasValidStripe = DriverPayoutHelper.isValidStripeAccountId(row.stripeAccountId);
            final unpaidOrders = row.deliveredOrders.where((o) => !o.driverPaid).toList();
            return DataRow(
              cells: [
                DataCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.driverName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      if (row.driverPhone.isNotEmpty || row.vehicleType != null)
                        Text(
                          [if (row.driverPhone.isNotEmpty) row.driverPhone, if (row.vehicleType != null) row.vehicleType!].join(' • '),
                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                    ],
                  ),
                ),
                DataCell(
                  Text(
                    '${row.deliveredOrdersCount}${row.inProgressOrdersCount > 0 ? ' (+${row.inProgressOrdersCount})' : ''}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                DataCell(Text(_formatEuro(row.totalOrderVolume), style: const TextStyle(color: Colors.white70))),
                DataCell(Text(_formatEuro(row.totalAmountDue), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                DataCell(Text(_formatEuro(row.paidAmount), style: const TextStyle(color: Colors.lightBlueAccent))),
                DataCell(
                  Text(
                    _formatEuro(row.unpaidAmount),
                    style: TextStyle(
                      color: row.unpaidAmount > 0 ? Colors.orangeAccent : AppTheme.emeraldGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                DataCell(
                  InkWell(
                    onTap: () => _showEditDriverStripeDialog(
                      context,
                      driverId: row.driverId,
                      driverName: row.driverName,
                      currentStripeId: row.stripeAccountId,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: (hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hasValidStripe ? _shortStripeId(row.stripeAccountId!) : 'Configurer',
                            style: TextStyle(
                              color: hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit,
                            size: 13,
                            color: hasValidStripe ? Colors.lightBlueAccent : Colors.orangeAccent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          _selectedDriverId = row.driverId;
                          _activeView = _RecapView.byOrder;
                        }),
                        child: const Text('Détail'),
                      ),
                      const SizedBox(width: 4),
                      if (row.unpaidOrdersCount > 0) ...[
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: hasValidStripe ? AppTheme.emeraldGreen : Colors.orangeAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: _isBatchUpdating
                              ? null
                              : () => _payOrdersViaStripe(
                                    context,
                                    driverId: row.driverId,
                                    driverName: row.driverName,
                                    stripeAccountId: row.stripeAccountId,
                                    unpaidOrders: unpaidOrders,
                                  ),
                          icon: const Icon(Icons.payments_outlined, size: 15, color: Colors.white),
                          label: Text(
                            hasValidStripe ? 'Payer Stripe' : 'Stripe',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: 'Marquer soldé manuellement sans virement Stripe',
                          child: TextButton(
                            onPressed: _isBatchUpdating ? null : () => _markDriverOrdersPaid(context, row),
                            child: const Text('Manuel', style: TextStyle(color: Colors.white54, fontSize: 11)),
                          ),
                        ),
                      ] else
                        _statusPill('Soldé', AppTheme.emeraldGreen),
                    ],
                  ),
                ),
              ],
            );
          }),
          DataRow(
            color: WidgetStateProperty.all(AppTheme.emeraldGreen.withValues(alpha: 0.1)),
            cells: [
              DataCell(Text('TOTAL (${rows.length})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              DataCell(Text('$sumDelivered${sumInProgress > 0 ? ' (+$sumInProgress)' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumVolume)), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumDue)), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold))),
              DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumPaid)), style: const TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold))),
              DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumUnpaid)), style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold))),
              const DataCell(SizedBox.shrink()),
              const DataCell(SizedBox.shrink()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildByPeriodSection(List<PeriodSummaryRow> rows, bool isMobile) {
    Widget granularityChip(PayoutPeriodGranularity g, String label) {
      final selected = _periodGranularity == g;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
        backgroundColor: Colors.white10,
        labelStyle: TextStyle(
          color: selected ? AppTheme.emeraldGreen : Colors.white70,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
        ),
        side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white12),
        onSelected: (_) => setState(() => _periodGranularity = g),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Regrouper par :', style: TextStyle(color: Colors.white70, fontSize: 13)),
            granularityChip(PayoutPeriodGranularity.day, 'Par Jour'),
            granularityChip(PayoutPeriodGranularity.week, 'Par Semaine'),
            granularityChip(PayoutPeriodGranularity.month, 'Par Mois'),
          ],
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          const GlassContainer(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('Aucune course livrée sur cette période.', style: TextStyle(color: Colors.white70)),
            ),
          )
        else if (isMobile)
          Column(
            children: rows.map((row) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassContainer(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text(row.periodLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
                          Text(_formatEuro(row.totalAmountDue), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 16)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        children: [
                          Text('${row.deliveredOrdersCount} course(s)', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          Text('${row.activeDriversCount} livreur(s)', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          Text('Payé : ${_formatEuro(row.paidAmount)}', style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 12)),
                          Text('Reste : ${_formatEuro(row.unpaidAmount)}', style: TextStyle(color: row.unpaidAmount > 0 ? Colors.orangeAccent : AppTheme.emeraldGreen, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          )
        else
          Builder(
            builder: (context) {
              int sumOrders = 0;
              double sumVolume = 0;
              double sumDue = 0;
              double sumPaid = 0;
              double sumUnpaid = 0;
              for (final r in rows) {
                sumOrders += r.deliveredOrdersCount;
                sumVolume += r.totalOrderVolume;
                sumDue += r.totalAmountDue;
                sumPaid += r.paidAmount;
                sumUnpaid += r.unpaidAmount;
              }
              return _buildTableContainer(
                DataTable(
                  headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
                  columns: const [
                    DataColumn(label: Text('Période', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Livreurs actifs', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                    DataColumn(label: Text('Courses', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                    DataColumn(label: Text('CA livré', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                    DataColumn(label: Text('Montant dû', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                    DataColumn(label: Text('Déjà payé', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                    DataColumn(label: Text('Reste à payer', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
                  ],
                  rows: [
                    ...rows.map((row) {
                      return DataRow(
                        cells: [
                          DataCell(Text(row.periodLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                          DataCell(Text('${row.activeDriversCount}', style: const TextStyle(color: Colors.white70))),
                          DataCell(Text('${row.deliveredOrdersCount}', style: const TextStyle(color: Colors.white))),
                          DataCell(Text(_formatEuro(row.totalOrderVolume), style: const TextStyle(color: Colors.white70))),
                          DataCell(Text(_formatEuro(row.totalAmountDue), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                          DataCell(Text(_formatEuro(row.paidAmount), style: const TextStyle(color: Colors.lightBlueAccent))),
                          DataCell(
                            Text(
                              _formatEuro(row.unpaidAmount),
                              style: TextStyle(
                                color: row.unpaidAmount > 0 ? Colors.orangeAccent : AppTheme.emeraldGreen,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      );
                    }),
                    DataRow(
                      color: WidgetStateProperty.all(AppTheme.emeraldGreen.withValues(alpha: 0.1)),
                      cells: [
                        DataCell(Text('TOTAL (${rows.length})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                        const DataCell(Text('—', style: TextStyle(color: Colors.white54))),
                        DataCell(Text('$sumOrders', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                        DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumVolume)), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                        DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumDue)), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold))),
                        DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumPaid)), style: const TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold))),
                        DataCell(Text(_formatEuro(DriverPayoutHelper.roundCurrency(sumUnpaid)), style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildByOrderSection({
    required List<OrderModel> deliveredOrders,
    required Map<String, Map<String, dynamic>> usersById,
    required double totalDue,
    required double totalUnpaid,
    required bool isMobile,
  }) {
    if (deliveredOrders.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('Aucune commande livrée correspondante.', style: TextStyle(color: Colors.white70)),
        ),
      );
    }

    if (isMobile) {
      return Column(
        children: deliveredOrders.map((order) {
          final date = DriverPayoutHelper.effectiveOrderDate(order);
          final dId = order.driverId?.trim() ?? '';
          final driverName = DriverPayoutHelper.resolveDriverName(
            dId,
            driverProfiles: usersById,
            fallbackOrderName: order.driverName,
          );
          final driverStripeId = usersById[dId]?['stripeAccountId']?.toString().trim();
          final hasValidStripe = DriverPayoutHelper.isValidStripeAccountId(driverStripeId);
          final payout = DriverPayoutHelper.resolveOrderPayout(order);
          final shortId = order.id.length > 6 ? order.id.substring(0, 6).toUpperCase() : order.id.toUpperCase();

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassContainer(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('#$shortId • ${_formatDateTime(date)}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      _statusPill(
                        order.driverPaid
                            ? (order.driverStripeTransferId != null ? 'Stripe' : 'Payé')
                            : 'À payer',
                        order.driverPaid ? AppTheme.emeraldGreen : Colors.orangeAccent,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('$driverName • ${order.restaurantName}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Total cmd : ${_formatEuro(order.totalAmount)}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Dû : ${_formatEuro(payout)}',
                            style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit, size: 17, color: Colors.white60),
                            tooltip: 'Ajuster le montant',
                            onPressed: () => _showEditPayoutDialog(context, order, driverName),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (!order.driverPaid && hasValidStripe)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
                          onPressed: _isBatchUpdating
                              ? null
                              : () => _payOrdersViaStripe(
                                    context,
                                    driverId: dId,
                                    driverName: driverName,
                                    stripeAccountId: driverStripeId,
                                    unpaidOrders: [order],
                                  ),
                          icon: const Icon(Icons.payments_outlined, size: 15, color: Colors.white),
                          label: const Text('Payer Stripe', style: TextStyle(color: Colors.white, fontSize: 12)),
                        ),
                      TextButton(
                        onPressed: () => _toggleOrderPaid(order, !order.driverPaid),
                        child: Text(
                          order.driverPaid ? 'Annuler paiement' : 'Marquer payé',
                          style: TextStyle(color: order.driverPaid ? Colors.orangeAccent : Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTableContainer(
          DataTable(
            headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
            columns: const [
              DataColumn(label: Text('Date', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Commande', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Livreur', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Restaurant', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Total Cmd', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
              DataColumn(label: Text('Dû Livreur', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)), numeric: true),
              DataColumn(label: Text('Règlement', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Action', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold))),
            ],
            rows: deliveredOrders.map((order) {
              final date = DriverPayoutHelper.effectiveOrderDate(order);
              final dId = order.driverId?.trim() ?? '';
              final driverName = DriverPayoutHelper.resolveDriverName(
                dId,
                driverProfiles: usersById,
                fallbackOrderName: order.driverName,
              );
              final driverStripeId = usersById[dId]?['stripeAccountId']?.toString().trim();
              final hasValidStripe = DriverPayoutHelper.isValidStripeAccountId(driverStripeId);
              final payout = DriverPayoutHelper.resolveOrderPayout(order);
              final shortId = order.id.length > 6 ? order.id.substring(0, 6).toUpperCase() : order.id.toUpperCase();

              return DataRow(
                cells: [
                  DataCell(Text(_formatDateTime(date), style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  DataCell(Text('#$shortId', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                  DataCell(Text(driverName, style: const TextStyle(color: Colors.white))),
                  DataCell(Text(order.restaurantName, style: const TextStyle(color: Colors.white70))),
                  DataCell(Text(_formatEuro(order.totalAmount), style: const TextStyle(color: Colors.white70))),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatEuro(payout),
                          style: TextStyle(
                            color: order.driverPayout != null ? Colors.lightBlueAccent : AppTheme.emeraldGreen,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit, size: 16, color: Colors.white54),
                          tooltip: order.driverPayout != null ? 'Montant personnalisé (modifier)' : 'Ajuster le montant',
                          onPressed: () => _showEditPayoutDialog(context, order, driverName),
                        ),
                      ],
                    ),
                  ),
                  DataCell(
                    Tooltip(
                      message: order.driverStripeTransferId ?? '',
                      child: _statusPill(
                        order.driverPaid
                            ? (order.driverStripeTransferId != null ? 'Stripe' : 'Payé')
                            : 'À payer',
                        order.driverPaid ? AppTheme.emeraldGreen : Colors.orangeAccent,
                      ),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!order.driverPaid && hasValidStripe) ...[
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.emeraldGreen,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                            onPressed: _isBatchUpdating
                                ? null
                                : () => _payOrdersViaStripe(
                                      context,
                                      driverId: dId,
                                      driverName: driverName,
                                      stripeAccountId: driverStripeId,
                                      unpaidOrders: [order],
                                    ),
                            child: const Text('Payer Stripe', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 4),
                        ],
                        TextButton(
                          onPressed: () => _toggleOrderPaid(order, !order.driverPaid),
                          child: Text(
                            order.driverPaid ? 'Annuler' : 'Marquer payé',
                            style: TextStyle(
                              color: order.driverPaid ? Colors.orangeAccent : AppTheme.emeraldGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        GlassContainer(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${deliveredOrders.length} commande(s) livrée(s)',
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
              ),
              Text(
                'Total dû : ${_formatEuro(totalDue)}  •  Reste à payer : ${_formatEuro(totalUnpaid)}',
                style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTableContainer(Widget table) {
    return GlassContainer(
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, tableConstraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: tableConstraints.maxWidth),
              child: table,
            ),
          );
        },
      ),
    );
  }

  Widget _statusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}
