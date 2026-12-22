import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/order_push_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';
import '../../../widgets/order_dispute_dialog.dart';
import '../../../widgets/order_reassignment_dialog.dart';

class LiveOrdersTab extends StatefulWidget {
  const LiveOrdersTab({super.key});

  @override
  State<LiveOrdersTab> createState() => _LiveOrdersTabState();
}

class _LiveOrdersTabState extends State<LiveOrdersTab> {
  DateTimeRange? _selectedDateRange;
  int? _selectedStatus;
  String? _selectedRestaurantName;
  String _customerSearchQuery = '';
  String _orderIdSearchQuery = '';
  bool _isProcessingTransfers = false;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _cronStatusStream;

  @override
  void initState() {
    super.initState();
    _cronStatusStream = FirebaseFirestore.instance
        .collection('settings')
        .doc('cron_restaurant_transfers')
        .snapshots();
  }

  Future<void> _runRestaurantJ5Transfers() async {
    setState(() => _isProcessingTransfers = true);
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        throw Exception('Authentification Admin requise.');
      }
      final response = await http
          .post(
            Uri.parse('https://openfood.fr/api/process_restaurant_transfers.php'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode({'action': 'process_due'}),
          )
          .timeout(const Duration(seconds: 45));
      final data = jsonDecode(response.body);
      if (response.statusCode != 200 || data is! Map || data['success'] != true) {
        throw Exception((data is Map ? data['error'] : null) ?? 'Erreur virements J+5 (HTTP ${response.statusCode}).');
      }
      final transferred = (data['transferredCount'] as num?)?.toInt() ?? 0;
      final escrowed = (data['escrowedCount'] as num?)?.toInt() ?? 0;
      final totalEur = (data['totalTransferredEur'] as num?)?.toDouble() ?? 0.0;
      final notDue = (data['skippedNotDueCount'] as num?)?.toInt() ?? 0;
      final held = (data['skippedHoldCount'] as num?)?.toInt() ?? 0;
      final failed = (data['failedCount'] as num?)?.toInt() ?? 0;
      final rawResults = data['results'] is List ? (data['results'] as List) : const [];
      final issueEntries = rawResults
          .whereType<Map>()
          .where((r) {
            final st = (r['status'] ?? '').toString();
            return st == 'failed' || st == 'blocked_refund_or_dispute' || st == 'pending_account';
          })
          .toList();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Virements restaurants J+5 : $transferred effectué(s) '
            '(${totalEur.toStringAsFixed(2).replaceAll('.', ',')} €)'
            '${escrowed > 0 ? ' • $escrowed isolé(s) en séquestre' : ''}'
            ' • $notDue en attente < J+5'
            '${held > 0 ? ' • $held gelé(s)' : ''}'
            '${failed > 0 ? ' • $failed échec(s)' : ''}',
          ),
          backgroundColor: failed > 0 ? Colors.orangeAccent : AppTheme.emeraldGreen,
          duration: const Duration(seconds: 5),
        ),
      );

      if (failed > 0 && issueEntries.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppTheme.lighterDarkBackground,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.orangeAccent),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Détails des virements J+5 en échec',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: issueEntries.map((entry) {
                    final oid = (entry['orderId'] ?? '').toString();
                    final shortId = oid.length > 8 ? oid.substring(0, 8).toUpperCase() : oid.toUpperCase();
                    final st = (entry['status'] ?? '').toString();
                    final err = (entry['error'] ?? '').toString().trim();
                    final label = st == 'pending_account'
                        ? 'Compte Stripe Connect restaurant manquant'
                        : st == 'blocked_refund_or_dispute'
                            ? 'Commande remboursée ou contestée sur Stripe'
                            : (err.isNotEmpty ? err : 'Échec virement Stripe');
                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#$shortId ($st)',
                            style: const TextStyle(
                              color: Colors.orangeAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            label,
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer', style: TextStyle(color: AppTheme.emeraldGreen)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur virements J+5 : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _isProcessingTransfers = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;

        return Padding(
          padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Suivi en Direct',
                    style: TextStyle(
                      fontSize: isMobile ? 24 : 32,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _isProcessingTransfers ? null : _runRestaurantJ5Transfers,
                        icon: _isProcessingTransfers
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.account_balance_outlined, size: 17, color: Colors.white),
                        label: Text(
                          _isProcessingTransfers
                              ? 'Virements J+5...'
                              : 'Exécuter virements restaurants J+5',
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                      ),
                      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        stream: _cronStatusStream,
                        builder: (context, cronSnap) {
                          final cronData = cronSnap.data?.data();
                          final rawLastRun = cronData?['lastRunAt'];
                          final DateTime? lastRunDt = rawLastRun is Timestamp
                              ? rawLastRun.toDate()
                              : (rawLastRun is String ? DateTime.tryParse(rawLastRun)?.toLocal() : null);
                          final triggeredBy = (cronData?['triggeredBy'] ?? '').toString().trim();
                          final lastError = (cronData?['lastError'] ?? '').toString().trim();
                          final label = lastRunDt != null
                              ? 'Dernier passage J+5 : ${DateFormat('dd/MM HH:mm').format(lastRunDt)}'
                                  '${triggeredBy.isNotEmpty ? ' ($triggeredBy)' : ''}'
                              : 'Aucun passage Cron enregistré';
                          final hasErr = lastError.isNotEmpty;
                          return Tooltip(
                            message: hasErr ? 'Dernière erreur : $lastError' : label,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: (hasErr ? Colors.orangeAccent : AppTheme.emeraldGreen).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: (hasErr ? Colors.orangeAccent : AppTheme.emeraldGreen).withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    hasErr ? Icons.warning_amber_rounded : Icons.schedule_rounded,
                                    color: hasErr ? Colors.orangeAccent : AppTheme.emeraldGreen,
                                    size: 15,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    label,
                                    style: TextStyle(
                                      color: hasErr ? Colors.orangeAccent : Colors.white70,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.redAccent),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Mode Administrateur',
                              style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                ],
              ),
              const SizedBox(height: 16),
          // FILTRES
          GlassContainer(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(Icons.filter_list, color: Colors.white70),
                const Text('Filtres :', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                // Filtre Statut
                DropdownButton<int?>(
                  value: _selectedStatus,
                  dropdownColor: AppTheme.lighterDarkBackground,
                  hint: const Text('Tous les états', style: TextStyle(color: Colors.white70)),
                  style: const TextStyle(color: Colors.white),
                  underline: Container(height: 1, color: Colors.white24),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Tous les états')),
                    DropdownMenuItem(value: 0, child: Text('En Attente / Temps Écoulé')),
                    DropdownMenuItem(value: 1, child: Text('En Préparation')),
                    DropdownMenuItem(value: 2, child: Text('En Route')),
                    DropdownMenuItem(value: 3, child: Text('Livré')),
                    DropdownMenuItem(value: 4, child: Text('Annulé')),
                  ],
                  onChanged: (val) => setState(() => _selectedStatus = val),
                ),
                // Filtre Date (Plage)
                TextButton.icon(
                  onPressed: () async {
                    final range = await showDateRangePicker(
                      context: context,
                      initialDateRange: _selectedDateRange,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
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
                    if (range != null) {
                      setState(() => _selectedDateRange = range);
                    }
                  },
                  icon: const Icon(Icons.calendar_today, color: AppTheme.emeraldGreen, size: 18),
                  label: Text(
                    _selectedDateRange != null 
                        ? '${DateFormat('dd/MM/yyyy').format(_selectedDateRange!.start)} - ${DateFormat('dd/MM/yyyy').format(_selectedDateRange!.end)}' 
                        : 'Toutes les dates',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (_selectedDateRange != null)
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.redAccent, size: 18),
                    onPressed: () => setState(() => _selectedDateRange = null),
                    tooltip: 'Effacer les dates',
                  ),
                // Filtre Restaurant (Menu déroulant dynamique)
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('restaurants').snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));
                    }
                    final restaurants = snapshot.data!.docs;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String?>(
                          value: _selectedRestaurantName,
                          dropdownColor: AppTheme.lighterDarkBackground,
                          hint: const Text('Tous les restaurants', style: TextStyle(color: Colors.white70)),
                          style: const TextStyle(color: Colors.white),
                          icon: const Icon(Icons.arrow_drop_down, color: AppTheme.emeraldGreen),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('Tous les restaurants')),
                            ...restaurants.map((doc) {
                              final name = doc['name'] as String? ?? 'Inconnu';
                              return DropdownMenuItem<String?>(
                                value: name.toLowerCase(),
                                child: Text(name),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            setState(() {
                              _selectedRestaurantName = val;
                            });
                          },
                        ),
                      ),
                    );
                  },
                ),
                // Filtre Client (Nom ou Tél)
                SizedBox(
                  width: 220,
                  child: TextField(
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Client (Nom ou Tél)...',
                      hintStyle: const TextStyle(color: Colors.white54),
                      prefixIcon: const Icon(Icons.person_search, color: Colors.white54, size: 18),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      filled: true,
                      fillColor: Colors.white12,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _customerSearchQuery = val.trim().toLowerCase();
                      });
                    },
                  ),
                ),
                // Filtre ID Commande
                SizedBox(
                  width: 160,
                  child: TextField(
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'N° Commande...',
                      hintStyle: const TextStyle(color: Colors.white54),
                      prefixIcon: const Icon(Icons.tag, color: Colors.white54, size: 18),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      filled: true,
                      fillColor: Colors.white12,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _orderIdSearchQuery = val.trim().toLowerCase();
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('orders')
                .orderBy('createdAt', descending: true)
                .limit((_customerSearchQuery.isNotEmpty || _orderIdSearchQuery.isNotEmpty || _selectedDateRange != null) ? 1000 : 200)
                .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
                if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));

                final docs = snapshot.data?.docs ?? [];
                
                var orders = docs.map((doc) => OrderModel.fromFirestore(doc)).toList();
                
                // Application des filtres locaux
                final now = DateTime.now();
                
                if (_selectedStatus != null) {
                  orders = orders.where((o) => o.status == _selectedStatus).toList();
                }
                if (_selectedDateRange != null) {
                  orders = orders.where((o) {
                    final start = DateTime(_selectedDateRange!.start.year, _selectedDateRange!.start.month, _selectedDateRange!.start.day);
                    final end = DateTime(_selectedDateRange!.end.year, _selectedDateRange!.end.month, _selectedDateRange!.end.day, 23, 59, 59);
                    return o.createdAt.isAfter(start) && o.createdAt.isBefore(end);
                  }).toList();
                }
                if (_selectedRestaurantName != null && _selectedRestaurantName!.isNotEmpty) {
                  orders = orders.where((o) => o.restaurantName.toLowerCase().contains(_selectedRestaurantName!)).toList();
                }
                if (_customerSearchQuery.isNotEmpty) {
                  orders = orders.where((o) {
                    final n = o.customerName?.toLowerCase() ?? '';
                    final p = o.customerPhone?.toLowerCase() ?? '';
                    return n.contains(_customerSearchQuery) || p.contains(_customerSearchQuery);
                  }).toList();
                }
                if (_orderIdSearchQuery.isNotEmpty) {
                  orders = orders.where((o) => o.id.toLowerCase().contains(_orderIdSearchQuery)).toList();
                }

                if (orders.isEmpty) {
                  return const GlassContainer(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text("Aucune commande ne correspond aux filtres actuels.", style: TextStyle(color: Colors.white70)),
                    ),
                  );
                }

                return LayoutBuilder(
                  builder: (context, gridConstraints) {
                    int crossAxisCount = 3;
                    if (gridConstraints.maxWidth < 768) {
                      crossAxisCount = 1;
                    } else if (gridConstraints.maxWidth < 1250) {
                      crossAxisCount = 2;
                    }

                    final extent = gridConstraints.maxWidth < 650 ? 575.0 : 535.0;
                    final spacing = gridConstraints.maxWidth < 650 ? 12.0 : 20.0;

                    return GridView.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisExtent: extent,
                        crossAxisSpacing: spacing,
                        mainAxisSpacing: spacing,
                      ),
                      itemCount: orders.length,
                      itemBuilder: (context, index) {
                        return _AdminOrderCard(order: orders[index]);
                      },
                    );
                  }
                );
              },
            ),
          ),
        ],
      ),
    );
      },
    );
  }
}

class _AdminOrderCard extends StatefulWidget {
  final OrderModel order;
  const _AdminOrderCard({required this.order});

  @override
  State<_AdminOrderCard> createState() => _AdminOrderCardState();
}

class _AdminOrderCardState extends State<_AdminOrderCard> {
  Timer? _timer;
  String? _driverName;
  String? _driverPhone;
  bool _isLoadingDriver = false;
  bool _isProcessingAction = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted) setState(() {});
    });
    _fetchDriver();
  }

  @override
  void didUpdateWidget(covariant _AdminOrderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order.driverId != widget.order.driverId) {
      _fetchDriver();
    }
  }

  Future<void> _fetchDriver() async {
    final driverId = widget.order.driverId;
    if (driverId == null || driverId.isEmpty) {
      if (mounted) setState(() { _driverName = null; _driverPhone = null; });
      return;
    }
    
    if (mounted) setState(() => _isLoadingDriver = true);
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(driverId).get();
      if (doc.exists && mounted) {
        final data = doc.data()!;
        setState(() {
          _driverName = data['name'];
          // Assuming users collection might store phone or email
          _driverPhone = data['phone'] ?? data['email'];
        });
      }
    } catch (e) {
      debugPrint("Error fetching driver: $e");
    } finally {
      if (mounted) setState(() => _isLoadingDriver = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

    Future<void> _handleCapturePayment(String orderId) async {
    setState(() => _isProcessingAction = true);
    try {
      final doc = await FirebaseFirestore.instance.collection('orders').doc(orderId).get();
      final data = doc.data() ?? {};
      final paymentIntentId = data['stripePaymentIntentId'] as String?;

      if (paymentIntentId != null && paymentIntentId.isNotEmpty && !paymentIntentId.startsWith('pi_mock')) {
        final response = await http.post(
          Uri.parse('https://openfood.fr/api/manage_payment_intent.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'paymentIntentId': paymentIntentId,
            'action': 'capture',
          }),
        );
        if (response.statusCode != 200) {
          final resData = jsonDecode(response.body);
          throw Exception(resData['error'] ?? "Erreur lors du débit Stripe (Code ${response.statusCode})");
        }
      }

      await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
        'paymentStatus': 'captured',
        'status': 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      unawaited(OrderPushService.notifyStatusChanged(orderId: orderId, status: 1));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Paiement Stripe débité avec succès. Commande acceptée !'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur : $e', style: const TextStyle(color: Colors.white, fontSize: 13)),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _forceValidateOrder(String orderId) async {
    setState(() => _isProcessingAction = true);
    try {
      await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
        'paymentStatus': 'captured_manual_override',
        'status': 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      unawaited(OrderPushService.notifyStatusChanged(orderId: orderId, status: 1));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Commande validée manuellement.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _handleCancelPayment(String orderId) async {
    setState(() => _isProcessingAction = true);
    try {
      final doc = await FirebaseFirestore.instance.collection('orders').doc(orderId).get();
      final data = doc.data() ?? {};
      final paymentIntentId = data['stripePaymentIntentId'] as String?;

      if (paymentIntentId != null && paymentIntentId.isNotEmpty && !paymentIntentId.startsWith('pi_mock')) {
        await http.post(
          Uri.parse('https://openfood.fr/api/manage_payment_intent.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'paymentIntentId': paymentIntentId,
            'action': 'cancel',
          }),
        );
      }

      await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
        'paymentStatus': 'cancelled',
        'status': 4,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      unawaited(OrderPushService.notifyStatusChanged(orderId: orderId, status: 4));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Empreinte annulée. Commande refusée.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur : $e', style: const TextStyle(color: Colors.white, fontSize: 13)),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _updateStatusDirect(String orderId, int newStatus) async {
    setState(() => _isProcessingAction = true);
    try {
      final updateData = <String, dynamic>{
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (newStatus == 3) {
        updateData['deliveredAt'] = FieldValue.serverTimestamp();
      }
      await FirebaseFirestore.instance.collection('orders').doc(orderId).update(updateData);
      unawaited(OrderPushService.notifyStatusChanged(orderId: orderId, status: newStatus));

      bool invoiceSent = false;
      if (newStatus == 3) {
        try {
          final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
          if (idToken != null && idToken.isNotEmpty) {
            final mailResp = await http
                .post(
                  Uri.parse('https://openfood.fr/api/send_order_email.php'),
                  headers: {
                    'Content-Type': 'application/json',
                    'Authorization': 'Bearer $idToken',
                    'X-Firebase-Token': idToken,
                  },
                  body: jsonEncode({
                    'orderId': orderId,
                    'type': 'order_delivered',
                  }),
                )
                .timeout(const Duration(seconds: 12));
            if (mailResp.statusCode == 200) {
              final mailData = jsonDecode(mailResp.body);
              invoiceSent = mailData is Map && mailData['emailSent'] == true;
            }
          }
        } catch (e) {
          debugPrint('Avertissement envoi facture client ($orderId) : $e');
        }
        try {
          final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
          if (idToken != null && idToken.isNotEmpty) {
            await http
                .post(
                  Uri.parse('https://openfood.fr/api/transfer_order_driver.php'),
                  headers: {
                    'Content-Type': 'application/json',
                    'Authorization': 'Bearer $idToken',
                    'X-Firebase-Token': idToken,
                  },
                  body: jsonEncode({'orderId': orderId}),
                )
                .timeout(const Duration(seconds: 12));
          }
        } catch (e) {
          debugPrint('Avertissement transfert livreur ($orderId) : $e');
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              newStatus == 3 && invoiceSent
                  ? 'Statut mis à jour : Livré (facture envoyée au client)'
                  : 'Statut de la commande mis à jour : ${_getStatusText(newStatus, 0)}',
            ),
            backgroundColor: AppTheme.emeraldGreen,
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
    } finally {
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  String _getStatusText(int status, int elapsedMinutes) {
    switch (status) {
      case 0: return elapsedMinutes >= 5 ? 'Temps Écoulé' : 'En Attente';
      case 1: return 'En Préparation';
      case 2: return 'En Route';
      case 3: return 'Livré';
      case 4: return 'Annulé';
      default: return 'Inconnu';
    }
  }

  Color _getStatusColor(int status, int elapsedMinutes) {
    switch (status) {
      case 0: return elapsedMinutes >= 5 ? const Color(0xFFE53935) : const Color(0xFFF5820A);
      case 1: return Colors.orangeAccent;
      case 2: return Colors.blueAccent;
      case 3: return AppTheme.emeraldGreen;
      case 4: return Colors.grey;
      default: return Colors.white;
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final now = DateTime.now();
    final elapsedMinutes = now.difference(order.createdAt).inMinutes;
    final isExpired = order.status == 0 && elapsedMinutes >= 5;

    return GlassContainer(
      padding: const EdgeInsets.all(16),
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
                    Text(order.restaurantName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text('#${order.id.substring(0, 6).toUpperCase()} • ${DateFormat('HH:mm').format(order.createdAt)}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    if (order.payoutHold || (order.refundedAmount ?? 0) > 0 || order.restaurantPaid)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (order.payoutHold)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.orangeAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.orangeAccent),
                                ),
                                child: const Text(
                                  'LITIGE / GELÉ',
                                  style: TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                            if ((order.refundedAmount ?? 0) > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.redAccent),
                                ),
                                child: Text(
                                  'REMB. ${order.refundedAmount!.toStringAsFixed(2).replaceAll('.', ',')} €',
                                  style: const TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                            if (order.restaurantPaid)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.emeraldGreen.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: AppTheme.emeraldGreen),
                                ),
                                child: const Text(
                                  'RESTO VIRÉ',
                                  style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _getStatusColor(order.status, elapsedMinutes),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: _getStatusColor(order.status, elapsedMinutes).withValues(alpha: 0.4),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      )
                    ],
                  ),
                  child: Text(
                    _getStatusText(order.status, elapsedMinutes).toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Timer
          Row(
            children: [
              Icon(isExpired ? Icons.warning_amber_rounded : Icons.timer, color: isExpired ? Colors.redAccent : Colors.amber, size: 16),
              const SizedBox(width: 4),
              Text(
                'Écoulé: $elapsedMinutes min${isExpired ? ' (Délai dépassé)' : ''}',
                style: TextStyle(color: isExpired ? Colors.redAccent : Colors.amber, fontWeight: FontWeight.bold, fontSize: 12),
              ),
              if (order.prepTimeMinutes != null) ...[
                const SizedBox(width: 8),
                const Text('|', style: TextStyle(color: Colors.white24)),
                const SizedBox(width: 8),
                Text('Prévu: ${order.prepTimeMinutes} min', style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ]
            ],
          ),
          const SizedBox(height: 12),
          // Info Client (Toujours visible pour l'administrateur, sauf si livrée > 30 min)
          Builder(
            builder: (context) {
              final isDelivered = order.status == 3;
              final deliveredTime = order.deliveredAt ?? order.createdAt;
              final isOldDelivery = isDelivered && now.difference(deliveredTime).inMinutes > 30;

              return Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(8)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.person, color: Colors.white54, size: 14),
                        const SizedBox(width: 4),
                        Expanded(child: Text(order.customerName ?? 'Client Inconnu', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.phone, color: Colors.white54, size: 14),
                        const SizedBox(width: 4),
                        Text(isOldDelivery ? 'Masqué (Délai dépassé)' : (order.customerPhone ?? 'Sans numéro'), style: TextStyle(color: isOldDelivery ? Colors.white38 : Colors.white70, fontSize: 12, fontStyle: isOldDelivery ? FontStyle.italic : FontStyle.normal)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.location_on, color: Colors.white54, size: 14),
                        const SizedBox(width: 4),
                        Expanded(child: Text(isOldDelivery ? 'Adresse masquée (Délai dépassé)' : (order.deliveryAddress ?? 'Adresse inconnue'), style: TextStyle(color: isOldDelivery ? Colors.white38 : Colors.white70, fontSize: 12, fontStyle: isOldDelivery ? FontStyle.italic : FontStyle.normal), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ],
                )
              );
            }
          ),
          const SizedBox(height: 12),
          
          // Driver Info & Réaffectation
          Builder(
            builder: (context) {
              final stage = DeliveryReassignmentHelper.resolveStage(order);
              final resolvedDriverName = (_driverName ?? order.driverName ?? '').trim();
              final resolvedDriverPhone = (_driverPhone ?? order.driverPhone ?? '').trim();
              final bool isAfterPickup = stage == DeliveryReassignmentStage.afterPickup;
              final bool isBeforePickup = stage == DeliveryReassignmentStage.beforePickup;
              final bool isUnassignedReady = stage == DeliveryReassignmentStage.unassignedReady;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isAfterPickup
                          ? Colors.redAccent.withValues(alpha: 0.12)
                          : Colors.blueAccent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: isAfterPickup
                          ? Border.all(color: Colors.redAccent.withValues(alpha: 0.4))
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.delivery_dining,
                              color: isAfterPickup ? Colors.redAccent : Colors.blueAccent,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _isLoadingDriver && resolvedDriverName.isEmpty
                                  ? const Text(
                                      'Chargement du livreur...',
                                      style: TextStyle(color: Colors.blueAccent, fontSize: 12),
                                    )
                                  : Text(
                                      order.hasAssignedDriver
                                          ? 'Livreur: ${resolvedDriverName.isNotEmpty ? resolvedDriverName : 'Livreur'}${resolvedDriverPhone.isNotEmpty ? ' ($resolvedDriverPhone)' : ''}'
                                          : 'Aucun livreur assigné',
                                      style: TextStyle(
                                        color: isAfterPickup
                                            ? Colors.red.shade200
                                            : Colors.blueAccent,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                            ),
                            if (order.reassignmentCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.orangeAccent.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Réaff. ${order.reassignmentCount}x',
                                  style: const TextStyle(
                                    color: Colors.orangeAccent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (order.hasAssignedDriver) ...[
                          const SizedBox(height: 4),
                          Text(
                            order.isPickedUpByDriver
                                ? 'Récupérée au resto à ${DateFormat('HH:mm').format(order.pickedUpAt!)}'
                                : 'Assignée • En attente de récupération au resto',
                            style: TextStyle(
                              color: order.isPickedUpByDriver
                                  ? Colors.red.shade200
                                  : Colors.orangeAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!_isProcessingAction &&
                      (isBeforePickup || isAfterPickup || isUnassignedReady)) ...[
                    const SizedBox(height: 6),
                    if (isAfterPickup)
                      ElevatedButton.icon(
                        onPressed: () {
                          showDialog<bool>(
                            context: context,
                            builder: (_) => OrderReassignmentDialog(
                              order: order,
                              currentDriverName: resolvedDriverName,
                              currentDriverPhone: resolvedDriverPhone,
                            ),
                          );
                        },
                        icon: const Icon(Icons.warning_amber_rounded, size: 15),
                        label: const Text(
                          'Réaffecter (déjà récupérée)',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      )
                    else if (isBeforePickup)
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog<bool>(
                            context: context,
                            builder: (_) => OrderReassignmentDialog(
                              order: order,
                              currentDriverName: resolvedDriverName,
                              currentDriverPhone: resolvedDriverPhone,
                            ),
                          );
                        },
                        icon: const Icon(Icons.swap_horiz, size: 15, color: Colors.orangeAccent),
                        label: const Text(
                          'Réaffecter la livraison',
                          style: TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.orangeAccent.withValues(alpha: 0.65)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog<bool>(
                            context: context,
                            builder: (_) => OrderReassignmentDialog(order: order),
                          );
                        },
                        icon: const Icon(
                          Icons.person_add_alt_1,
                          size: 15,
                          color: AppTheme.emeraldGreen,
                        ),
                        label: const Text(
                          'Affecter un livreur',
                          style: TextStyle(
                            color: AppTheme.emeraldGreen,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                            color: AppTheme.emeraldGreen.withValues(alpha: 0.65),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 10),

          Expanded(
            child: ListView.separated(
              itemCount: order.items.length,
              separatorBuilder: (_, _) => const Divider(color: Colors.white12),
              itemBuilder: (context, index) {
                final item = order.items[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    children: [
                      Text('${item['quantity']}x', style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(item['name'], style: const TextStyle(color: Colors.white)),
                      ),
                      Text('${item['price']} €', style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(color: Colors.white24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total:', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              Text('${order.totalAmount.toStringAsFixed(2)} €', style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          if (_isProcessingAction)
            const Padding(
              padding: EdgeInsets.only(top: 12.0),
              child: Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen)),
            )
          else if (order.paymentStatus == 'pending' && order.status == 0) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _handleCancelPayment(order.id),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, padding: const EdgeInsets.symmetric(vertical: 12)),
                    child: const Text('Refuser (Annuler)', style: TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _handleCapturePayment(order.id),
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen, padding: const EdgeInsets.symmetric(vertical: 12)),
                    child: const Text('Accepter (Débiter)', style: TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
              ],
            )
          ] else ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) => OrderDisputeDialog(order: order),
                    );
                  },
                  icon: Icon(
                    Icons.gavel_outlined,
                    size: 14,
                    color: order.payoutHold || (order.refundedAmount ?? 0) > 0
                        ? Colors.orangeAccent
                        : Colors.white70,
                  ),
                  label: Text(
                    'Litige / Remb.',
                    style: TextStyle(
                      color: order.payoutHold || (order.refundedAmount ?? 0) > 0
                          ? Colors.orangeAccent
                          : Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                PopupMenuButton<int>(
                  tooltip: 'Modifier le statut de la commande',
                  color: AppTheme.lighterDarkBackground,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Modifier ▾', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  itemBuilder: (context) => [
                    const PopupMenuItem(value: 1, child: Text('🧑‍🍳 En Préparation (Statut 1)', style: TextStyle(color: Colors.white))),
                    const PopupMenuItem(value: 2, child: Text('🛵 En Route (Statut 2)', style: TextStyle(color: Colors.white))),
                    const PopupMenuItem(value: 3, child: Text('✅ Livré (Statut 3)', style: TextStyle(color: Colors.white))),
                    const PopupMenuItem(value: 4, child: Text('❌ Annulé (Statut 4)', style: TextStyle(color: Colors.white))),
                  ],
                  onSelected: (newStatus) => _updateStatusDirect(order.id, newStatus),
                ),
              ],
            )
          ]
        ],
      ),
    );
  }
}
