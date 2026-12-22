import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/brevo_service.dart';
import '../../../services/driver_admin_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';
import '../../../widgets/order_reassignment_dialog.dart';

enum _DriverStatusFilter { all, online, onDelivery, offline, outdated }

/// Onglet Admin de suivi en temps réel des livreurs :
/// - Qui est en ligne & depuis quand
/// - Déconnexion à distance (passer hors ligne ou déconnecter le compte)
/// - Récapitulatif et historique complet du livreur
/// - Demande de mise à jour par Notification Push (FCM) ou SMS / WhatsApp
class DriverTrackingTab extends StatefulWidget {
  const DriverTrackingTab({super.key});

  @override
  State<DriverTrackingTab> createState() => _DriverTrackingTabState();
}

class _DriverTrackingTabState extends State<DriverTrackingTab> {
  late final Stream<QuerySnapshot> _driversStream;
  late final Stream<QuerySnapshot> _ordersStream;
  late final Stream<DocumentSnapshot> _appConfigStream;
  Timer? _clockTimer;

  _DriverStatusFilter _filter = _DriverStatusFilter.all;
  String _searchQuery = '';
  bool _isSendingGlobalPush = false;

  @override
  void initState() {
    super.initState();
    _driversStream = FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'livreur')
        .snapshots();
    _ordersStream = FirebaseFirestore.instance.collection('orders').snapshots();
    _appConfigStream = FirebaseFirestore.instance.collection('settings').doc('app_config').snapshots();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  String _formatDuration(Duration d) {
    if (d.isNegative) return '0 min';
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    if (hours >= 24) {
      final days = d.inDays;
      final remHours = hours.remainder(24);
      return '${days}j ${remHours}h';
    }
    if (hours > 0) {
      return '${hours}h ${mins.toString().padLeft(2, '0')}min';
    }
    if (mins > 0) return '$mins min';
    return '< 1 min';
  }

  String _formatEuro(double value) => '${value.toStringAsFixed(2).replaceAll('.', ',')} €';

  bool _hasFcmToken(Map<String, dynamic> data) {
    final primary = (data['fcmToken'] ?? '').toString().trim();
    if (primary.isNotEmpty) return true;
    final list = data['fcmTokens'];
    return list is List && list.any((e) => e.toString().trim().isNotEmpty);
  }

  Future<void> _confirmDisconnectDriver(
    BuildContext context, {
    required String driverId,
    required String driverName,
    required bool forceSignOut,
  }) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          forceSignOut
              ? 'Déconnecter le compte de $driverName ?'
              : 'Passer $driverName hors ligne ?',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              forceSignOut
                  ? 'Le livreur sera passé hors ligne ET déconnecté de son compte sur l’application mobile.'
                  : 'Le statut du livreur passera immédiatement hors ligne sur l’application (il pourra repasser en ligne plus tard).',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reasonCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Raison / message au livreur (optionnel)',
                hintText: 'Ex: Fin de service, pause requise...',
                hintStyle: TextStyle(color: Colors.white30),
                labelStyle: TextStyle(color: Colors.white54),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: Icon(forceSignOut ? Icons.logout : Icons.power_settings_new, size: 17),
            label: Text(forceSignOut ? 'Déconnecter' : 'Passer hors ligne'),
            style: ElevatedButton.styleFrom(
              backgroundColor: forceSignOut ? Colors.redAccent : Colors.orangeAccent,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true) return;

    try {
      await DriverAdminService.disconnectDriver(
        driverId: driverId,
        forceSignOut: forceSignOut,
        reason: reason,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              forceSignOut
                  ? '$driverName a été déconnecté à distance.'
                  : '$driverName a été passé hors ligne.',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _showPushUpdateDialog(
    BuildContext context, {
    String? driverId,
    String? driverName,
    required bool sendToAll,
    required String latestVersion,
  }) async {
    final msgCtrl = TextEditingController(
      text: latestVersion.isNotEmpty
          ? 'Une nouvelle version ($latestVersion) de l’application OpenFood est disponible. Appuyez ici pour la mettre à jour.'
          : 'Une nouvelle mise à jour de l’application OpenFood est disponible. Appuyez ici pour mettre à jour votre application.',
    );

    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.system_update, color: AppTheme.emeraldGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                sendToAll
                    ? 'Notification MàJ à tous les livreurs'
                    : 'Demander MàJ à $driverName',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Le livreur recevra une notification Push sur son téléphone (même app fermée). Un clic ouvrira la mise à jour Play Store / App Store.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: msgCtrl,
              maxLines: 3,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: const InputDecoration(
                labelText: 'Message de la notification',
                labelStyle: TextStyle(color: Colors.white54),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.notifications_active, size: 17),
            label: const Text('Envoyer la notification'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emeraldGreen,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    final message = msgCtrl.text.trim();
    msgCtrl.dispose();
    if (send != true) return;

    if (sendToAll && mounted) setState(() => _isSendingGlobalPush = true);
    final res = await DriverAdminService.sendDriverPush(
      type: 'app_update',
      driverId: driverId,
      sendToAll: sendToAll,
      message: message,
      latestVersion: latestVersion,
    );
    if (sendToAll && mounted) setState(() => _isSendingGlobalPush = false);

    if (!context.mounted) return;
    if (!res.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Échec envoi Push : ${res.error}'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.targetCount == 0
              ? 'Aucun appareil livreur n’a encore enregistré son token Push (proposez plutôt un SMS).'
              : 'Notification Push envoyée : ${res.sentCount}/${res.targetCount} appareil(s) notifié(s).',
        ),
        backgroundColor: res.sentCount > 0 ? AppTheme.emeraldGreen : Colors.orangeAccent,
      ),
    );
  }

  Future<void> _showSmsDialog(
    BuildContext context, {
    required String driverName,
    required String phone,
    required String latestVersion,
    required String playStoreUrl,
    required String appStoreUrl,
  }) async {
    final smsCtrl = TextEditingController(
      text: DriverAdminService.buildUpdateSmsText(
        driverName: driverName,
        latestVersion: latestVersion,
        playStoreUrl: playStoreUrl,
        appStoreUrl: appStoreUrl,
      ),
    );

    bool sendingBrevoSms = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.lighterDarkBackground,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.sms_outlined, color: Colors.lightBlueAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Contacter $driverName par SMS / WhatsApp',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  phone.isNotEmpty
                      ? 'Numéro du livreur : $phone'
                      : 'Aucun numéro de téléphone enregistré pour ce livreur (copiez le message pour lui envoyer manuellement).',
                  style: TextStyle(
                    color: phone.isNotEmpty ? AppTheme.emeraldGreen : Colors.orangeAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: smsCtrl,
                  maxLines: 6,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Message pré-rempli',
                    labelStyle: TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: smsCtrl.text));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Message copié dans le presse-papiers !'), backgroundColor: AppTheme.emeraldGreen),
                  );
                }
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copier'),
            ),
            if (phone.isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: () => DriverAdminService.openWhatsAppComposer(phone, smsCtrl.text),
                icon: const Icon(Icons.chat_bubble_outline, size: 16, color: AppTheme.emeraldGreen),
                label: const Text('WhatsApp', style: TextStyle(color: AppTheme.emeraldGreen)),
              ),
              OutlinedButton.icon(
                onPressed: () => DriverAdminService.openSmsComposer(phone, smsCtrl.text),
                icon: const Icon(Icons.sms_outlined, size: 16, color: Colors.lightBlueAccent),
                label: const Text('Ouvrir SMS', style: TextStyle(color: Colors.lightBlueAccent)),
              ),
              ElevatedButton.icon(
                onPressed: sendingBrevoSms
                    ? null
                    : () async {
                        setDialogState(() => sendingBrevoSms = true);
                        final res = await BrevoService.sendSms(
                          toPhone: phone,
                          message: smsCtrl.text,
                          tag: 'driver_update',
                        );
                        if (ctx.mounted) {
                          setDialogState(() => sendingBrevoSms = false);
                        }
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.success
                                  ? 'SMS envoyé à $driverName via Brevo'
                                      '${res.remainingCredits != null ? ' (crédits : ${res.remainingCredits!.toStringAsFixed(0)})' : ''} !'
                                  : (res.error ?? 'Échec envoi SMS via Brevo.'),
                            ),
                            backgroundColor: res.success ? AppTheme.emeraldGreen : Colors.redAccent,
                            duration: const Duration(seconds: 5),
                          ),
                        );
                        if (res.success && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      },
                icon: sendingBrevoSms
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(sendingBrevoSms ? 'Envoi...' : 'Envoyer via Brevo'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldGreen,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer', style: TextStyle(color: Colors.white60)),
            ),
          ],
        ),
      ),
    );
    smsCtrl.dispose();
  }

  void _showDriverHistoryDialog(
    BuildContext context, {
    required String driverName,
    required Map<String, dynamic> driverData,
    required List<OrderModel> driverOrders,
  }) {
    final deliveredOrders = driverOrders.where((o) => o.status == 3).toList();
    final cancelledOrders = driverOrders.where((o) => o.status == 4).toList();
    final inProgressOrders = driverOrders.where((o) => o.status == 1 || o.status == 2).toList();
    double totalEarnings = 0;
    int durationSumMin = 0;
    int durationCount = 0;
    for (final o in deliveredOrders) {
      totalEarnings += DriverPayoutHelper.resolveOrderPayout(o);
      if (o.deliveredAt != null) {
        final mins = o.deliveredAt!.difference(o.createdAt).inMinutes;
        if (mins >= 0 && mins <= 360) {
          durationSumMin += mins;
          durationCount++;
        }
      }
    }
    final avgMin = durationCount > 0 ? (durationSumMin / durationCount).round() : null;
    final rawSessions = (driverData['recentSessions'] as List<dynamic>?) ?? const [];

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: GlassContainer(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 820,
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.history, color: AppTheme.emeraldGreen, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Récapitulatif & Historique — $driverName',
                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${driverOrders.length} course(s) au total • ${deliveredOrders.length} livrée(s)',
                            style: const TextStyle(color: Colors.white60, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close, color: Colors.white60),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _miniKpi('Livrées', '${deliveredOrders.length}', AppTheme.emeraldGreen),
                    _miniKpi('En cours', '${inProgressOrders.length}', Colors.lightBlueAccent),
                    _miniKpi('Annulées', '${cancelledOrders.length}', Colors.redAccent),
                    _miniKpi('Gains cumulés', _formatEuro(totalEarnings), Colors.amberAccent),
                    _miniKpi('Temps moyen', avgMin != null ? '$avgMin min' : '-', Colors.white),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: DefaultTabController(
                    length: 2,
                    child: Column(
                      children: [
                        const TabBar(
                          indicatorColor: AppTheme.emeraldGreen,
                          labelColor: AppTheme.emeraldGreen,
                          unselectedLabelColor: Colors.white54,
                          tabs: [
                            Tab(text: 'Historique des courses'),
                            Tab(text: 'Sessions en ligne récentes'),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: TabBarView(
                            children: [
                              driverOrders.isEmpty
                                  ? const Center(child: Text('Aucune course enregistrée.', style: TextStyle(color: Colors.white54)))
                                  : ListView.separated(
                                      itemCount: driverOrders.length,
                                      separatorBuilder: (_, _) => const Divider(color: Colors.white12, height: 1),
                                      itemBuilder: (context, index) {
                                        final o = driverOrders[index];
                                        final dateStr = DateFormat('dd/MM/yyyy HH:mm').format(o.createdAt);
                                        final payout = DriverPayoutHelper.resolveOrderPayout(o);
                                        final statusLabel = switch (o.status) {
                                          2 => 'En cours',
                                          3 => 'Livrée',
                                          4 => 'Annulée',
                                          _ => 'Statut ${o.status}',
                                        };
                                        final statusColor = switch (o.status) {
                                          2 => Colors.lightBlueAccent,
                                          3 => AppTheme.emeraldGreen,
                                          4 => Colors.redAccent,
                                          _ => Colors.white70,
                                        };
                                        return ListTile(
                                          dense: true,
                                          title: Text(
                                            '#${o.shortOrderNumber} • ${o.restaurantName.split('·').first.trim()}',
                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                                          ),
                                          subtitle: Text(
                                            '$dateStr • ${o.deliveryAddress ?? 'Adresse inconnue'}',
                                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          trailing: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(statusLabel, style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 11.5)),
                                              Text(_formatEuro(payout), style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                              rawSessions.isEmpty
                                  ? const Center(
                                      child: Text(
                                        'Aucune session enregistrée pour le moment.\nLes sessions apparaîtront dès que le livreur utilisera l’app v1.0.3 (33)+.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: Colors.white54),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: rawSessions.length,
                                      separatorBuilder: (_, _) => const Divider(color: Colors.white12, height: 1),
                                      itemBuilder: (context, index) {
                                        final sess = rawSessions[rawSessions.length - 1 - index];
                                        if (sess is! Map) return const SizedBox.shrink();
                                        final start = _parseDate(sess['startedAt']);
                                        final end = _parseDate(sess['endedAt']);
                                        final mins = (sess['durationMinutes'] as num?)?.toInt();
                                        final endedBy = (sess['endedBy'] ?? 'driver').toString();
                                        return ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.access_time, color: AppTheme.emeraldGreen, size: 18),
                                          title: Text(
                                            start != null
                                                ? '${DateFormat('dd/MM HH:mm').format(start)} → ${end != null ? DateFormat('HH:mm').format(end) : '...'}'
                                                : 'Session',
                                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                          ),
                                          subtitle: Text(
                                            endedBy == 'admin' ? 'Déconnecté par l’admin' : 'Fin de service normale',
                                            style: TextStyle(
                                              color: endedBy == 'admin' ? Colors.orangeAccent : Colors.white54,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          trailing: Text(
                                            mins != null ? _formatDuration(Duration(minutes: mins)) : '-',
                                            style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 12.5),
                                          ),
                                        );
                                      },
                                    ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniKpi(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildFilterChip(_DriverStatusFilter filter, String label, int count, Color color) {
    final selected = _filter == filter;
    return ChoiceChip(
      label: Text('$label ($count)'),
      selected: selected,
      selectedColor: color.withValues(alpha: 0.22),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? color : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12.5,
      ),
      side: BorderSide(color: selected ? color : Colors.white24),
      onSelected: (_) => setState(() => _filter = filter),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: _appConfigStream,
      builder: (context, configSnap) {
        final cfgData = configSnap.data?.data() as Map<String, dynamic>? ?? const {};
        final String latestVersion = (cfgData['latest_version'] as String?) ?? '1.0.3';
        final int latestBuild = (cfgData['min_required_build'] as num?)?.toInt() ?? 33;
        final String playStoreUrl =
            (cfgData['play_store_url'] as String?) ?? DriverAdminService.defaultPlayStoreUrl;
        final String appStoreUrl =
            (cfgData['app_store_url'] as String?) ?? DriverAdminService.defaultAppStoreUrl;

        return StreamBuilder<QuerySnapshot>(
          stream: _driversStream,
          builder: (context, driversSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: _ordersStream,
              builder: (context, ordersSnap) {
                if (driversSnap.hasError) {
                  return Center(
                    child: Text('Erreur : ${driversSnap.error}', style: const TextStyle(color: Colors.redAccent)),
                  );
                }
                if (driversSnap.connectionState == ConnectionState.waiting && !driversSnap.hasData) {
                  return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                }

                final driverDocs = driversSnap.data?.docs ?? const [];
                final allOrders = (ordersSnap.data?.docs ?? const [])
                    .map((d) => OrderModel.fromFirestore(d))
                    .toList();

                final Map<String, List<OrderModel>> ordersByDriver = {};
                for (final o in allOrders) {
                  final dId = (o.driverId ?? '').trim();
                  if (dId.isNotEmpty) {
                    ordersByDriver.putIfAbsent(dId, () => []).add(o);
                  }
                }
                for (final list in ordersByDriver.values) {
                  list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
                }

                int onlineCount = 0;
                int onDeliveryCount = 0;
                int offlineCount = 0;
                int outdatedCount = 0;

                final now = DateTime.now();
                final List<_DriverRowData> rows = [];

                for (final doc in driverDocs) {
                  final data = Map<String, dynamic>.from(doc.data() as Map);
                  final id = doc.id;
                  final name = (data['name'] ?? '').toString().trim().isNotEmpty
                      ? data['name'].toString().trim()
                      : ((data['email'] ?? 'Livreur').toString());
                  final email = (data['email'] ?? '').toString().trim();
                  final phone = (data['phone'] ?? data['phoneNumber'] ?? '').toString().trim();
                  final bool isOnline = data['isOnline'] == true;
                  final DateTime? onlineSince = _parseDate(data['onlineSince']);
                  final DateTime? lastSeenAt = _parseDate(data['lastSeenAt']);
                  final DateTime? offlineAt = _parseDate(data['offlineAt']);
                  final String appVersion = (data['appVersion'] ?? '').toString().trim();
                  final int? appBuild = (data['appBuildNumber'] as num?)?.toInt();
                  final String platform = (data['appPlatform'] ?? '').toString().trim();

                  final dOrders = ordersByDriver[id] ?? const <OrderModel>[];
                  final activeOrders = dOrders.where((o) => o.status == 2).toList();
                  final bool isOutdated = appBuild == null || appBuild < latestBuild;

                  if (isOnline) {
                    onlineCount++;
                  } else {
                    offlineCount++;
                  }
                  if (activeOrders.isNotEmpty) onDeliveryCount++;
                  if (isOutdated) outdatedCount++;

                  rows.add(_DriverRowData(
                    id: id,
                    name: name,
                    email: email,
                    phone: phone,
                    data: data,
                    isOnline: isOnline,
                    onlineSince: onlineSince,
                    lastSeenAt: lastSeenAt,
                    offlineAt: offlineAt,
                    appVersion: appVersion,
                    appBuild: appBuild,
                    platform: platform,
                    hasPushToken: _hasFcmToken(data),
                    isOutdated: isOutdated,
                    orders: dOrders,
                    activeOrders: activeOrders,
                  ));
                }

                // Tri : en cours d'abord, puis en ligne (plus anciens d'abord), puis hors ligne récents
                rows.sort((a, b) {
                  if (a.activeOrders.isNotEmpty != b.activeOrders.isNotEmpty) {
                    return a.activeOrders.isNotEmpty ? -1 : 1;
                  }
                  if (a.isOnline != b.isOnline) {
                    return a.isOnline ? -1 : 1;
                  }
                  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
                });

                final filteredRows = rows.where((r) {
                  switch (_filter) {
                    case _DriverStatusFilter.online:
                      if (!r.isOnline) return false;
                    case _DriverStatusFilter.onDelivery:
                      if (r.activeOrders.isEmpty) return false;
                    case _DriverStatusFilter.offline:
                      if (r.isOnline) return false;
                    case _DriverStatusFilter.outdated:
                      if (!r.isOutdated) return false;
                    case _DriverStatusFilter.all:
                      break;
                  }
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    if (!r.name.toLowerCase().contains(q) &&
                        !r.email.toLowerCase().contains(q) &&
                        !r.phone.toLowerCase().contains(q)) {
                      return false;
                    }
                  }
                  return true;
                }).toList();

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 750;
                    return Padding(
                      padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Suivi Livreurs en Direct',
                                    style: TextStyle(
                                      fontSize: isMobile ? 22 : 30,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const Text(
                                    'Présence en ligne, déconnexion à distance, historique des courses et demande de mise à jour',
                                    style: TextStyle(color: Colors.white60, fontSize: 13),
                                  ),
                                ],
                              ),
                              ElevatedButton.icon(
                                onPressed: _isSendingGlobalPush
                                    ? null
                                    : () => _showPushUpdateDialog(
                                          context,
                                          sendToAll: true,
                                          latestVersion: latestVersion,
                                        ),
                                icon: _isSendingGlobalPush
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.system_update, size: 18),
                                label: const Text('Notifier tous (Mise à jour)'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.emeraldGreen,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _buildFilterChip(_DriverStatusFilter.all, 'Tous', rows.length, Colors.white),
                              _buildFilterChip(_DriverStatusFilter.online, 'En ligne', onlineCount, AppTheme.emeraldGreen),
                              _buildFilterChip(_DriverStatusFilter.onDelivery, 'En course', onDeliveryCount, Colors.lightBlueAccent),
                              _buildFilterChip(_DriverStatusFilter.offline, 'Hors ligne', offlineCount, Colors.white60),
                              _buildFilterChip(_DriverStatusFilter.outdated, 'MàJ recommandée', outdatedCount, Colors.orangeAccent),
                              SizedBox(
                                width: isMobile ? double.infinity : 260,
                                child: TextField(
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon: Icon(Icons.search, color: Colors.white54, size: 18),
                                    hintText: 'Rechercher un livreur...',
                                    hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                  ),
                                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Expanded(
                            child: filteredRows.isEmpty
                                ? const GlassContainer(
                                    padding: EdgeInsets.all(24),
                                    child: Center(
                                      child: Text(
                                        'Aucun livreur dans cette catégorie.',
                                        style: TextStyle(color: Colors.white60, fontSize: 16),
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: filteredRows.length,
                                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                                    itemBuilder: (context, index) {
                                      final row = filteredRows[index];
                                      final delivered = row.orders.where((o) => o.status == 3).toList();
                                      final todayStart = DateTime(now.year, now.month, now.day);
                                      final todayDelivered = delivered
                                          .where((o) => o.createdAt.isAfter(todayStart))
                                          .length;
                                      double totalGains = 0;
                                      for (final o in delivered) {
                                        totalGains += DriverPayoutHelper.resolveOrderPayout(o);
                                      }

                                      final String onlineText;
                                      if (row.isOnline && row.onlineSince != null) {
                                        final sinceDuration = now.difference(row.onlineSince!);
                                        onlineText =
                                            'EN LIGNE depuis ${_formatDuration(sinceDuration)} (à ${DateFormat('HH:mm').format(row.onlineSince!)})';
                                      } else if (row.isOnline) {
                                        onlineText = 'EN LIGNE';
                                      } else if (row.offlineAt != null || row.lastSeenAt != null) {
                                        final ref = row.offlineAt ?? row.lastSeenAt!;
                                        onlineText =
                                            'Hors ligne • vu le ${DateFormat('dd/MM HH:mm').format(ref)}';
                                      } else {
                                        onlineText = 'Hors ligne';
                                      }

                                      final bool staleHeartbeat = row.isOnline &&
                                          row.lastSeenAt != null &&
                                          now.difference(row.lastSeenAt!).inMinutes >= 5;

                                      return GlassContainer(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 12,
                                              runSpacing: 8,
                                              alignment: WrapAlignment.spaceBetween,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      width: 12,
                                                      height: 12,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: row.isOnline ? AppTheme.emeraldGreen : Colors.white38,
                                                        boxShadow: row.isOnline
                                                            ? [
                                                                BoxShadow(
                                                                  color: AppTheme.emeraldGreen.withValues(alpha: 0.6),
                                                                  blurRadius: 8,
                                                                ),
                                                              ]
                                                            : null,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          row.name,
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 16.5,
                                                            fontWeight: FontWeight.bold,
                                                          ),
                                                        ),
                                                        Text(
                                                          '${row.phone.isNotEmpty ? '${row.phone} • ' : ''}${row.email}',
                                                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 6,
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                      decoration: BoxDecoration(
                                                        color: (row.isOnline ? AppTheme.emeraldGreen : Colors.white24)
                                                            .withValues(alpha: 0.16),
                                                        borderRadius: BorderRadius.circular(10),
                                                        border: Border.all(
                                                          color: row.isOnline ? AppTheme.emeraldGreen : Colors.white24,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        onlineText,
                                                        style: TextStyle(
                                                          color: row.isOnline ? AppTheme.emeraldGreen : Colors.white70,
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                    if (row.activeOrders.isNotEmpty)
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                        decoration: BoxDecoration(
                                                          color: (row.activeOrders.first.isPickedUpByDriver
                                                                  ? Colors.redAccent
                                                                  : Colors.lightBlueAccent)
                                                              .withValues(alpha: 0.18),
                                                          borderRadius: BorderRadius.circular(10),
                                                        ),
                                                        child: Text(
                                                          'En course (#${row.activeOrders.first.shortOrderNumber}) • ${row.activeOrders.first.isPickedUpByDriver ? 'Récupérée' : 'Avant récup.'}',
                                                          style: TextStyle(
                                                            color: row.activeOrders.first.isPickedUpByDriver
                                                                ? Colors.red.shade200
                                                                : Colors.lightBlueAccent,
                                                            fontSize: 11.5,
                                                            fontWeight: FontWeight.bold,
                                                          ),
                                                        ),
                                                      ),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                                      decoration: BoxDecoration(
                                                        color: (row.isOutdated ? Colors.orangeAccent : Colors.white24)
                                                            .withValues(alpha: 0.16),
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                      child: Text(
                                                        row.appBuild != null
                                                            ? 'App v${row.appVersion.isNotEmpty ? row.appVersion : '1.0.3'} (${row.appBuild})${row.platform.isNotEmpty ? ' • ${row.platform}' : ''}'
                                                            : 'Version inconnue (ancienne app)',
                                                        style: TextStyle(
                                                          color: row.isOutdated ? Colors.orangeAccent : Colors.white70,
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                                      decoration: BoxDecoration(
                                                        color: (row.hasPushToken ? AppTheme.emeraldGreen : Colors.redAccent)
                                                            .withValues(alpha: 0.14),
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                      child: Text(
                                                        row.hasPushToken ? 'Push actif' : 'Sans token Push',
                                                        style: TextStyle(
                                                          color: row.hasPushToken ? AppTheme.emeraldGreen : Colors.redAccent,
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                            if (staleHeartbeat) ...[
                                              const SizedBox(height: 8),
                                              Text(
                                                'Signal GPS/app inactif depuis ${_formatDuration(now.difference(row.lastSeenAt!))} (possibilité app fermée en tâche de fond).',
                                                style: const TextStyle(color: Colors.orangeAccent, fontSize: 11.5),
                                              ),
                                            ],
                                            const SizedBox(height: 12),
                                            Wrap(
                                              spacing: 18,
                                              runSpacing: 6,
                                              children: [
                                                Text(
                                                  'Aujourd’hui : $todayDelivered course(s)',
                                                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                                ),
                                                Text(
                                                  'Total livrées : ${delivered.length}',
                                                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                                ),
                                                Text(
                                                  'Gains totaux : ${_formatEuro(totalGains)}',
                                                  style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12.5, fontWeight: FontWeight.bold),
                                                ),
                                              ],
                                            ),
                                            const Divider(color: Colors.white12, height: 22),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                OutlinedButton.icon(
                                                  onPressed: () => _showDriverHistoryDialog(
                                                    context,
                                                    driverName: row.name,
                                                    driverData: row.data,
                                                    driverOrders: row.orders,
                                                  ),
                                                  icon: const Icon(Icons.history, size: 16),
                                                  label: const Text('Historique'),
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor: Colors.white,
                                                    side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                                                  ),
                                                ),
                                                if (row.isOnline)
                                                  OutlinedButton.icon(
                                                    onPressed: () => _confirmDisconnectDriver(
                                                      context,
                                                      driverId: row.id,
                                                      driverName: row.name,
                                                      forceSignOut: false,
                                                    ),
                                                    icon: const Icon(Icons.power_settings_new, size: 16, color: Colors.orangeAccent),
                                                    label: const Text('Passer hors ligne', style: TextStyle(color: Colors.orangeAccent)),
                                                    style: OutlinedButton.styleFrom(
                                                      side: BorderSide(color: Colors.orangeAccent.withValues(alpha: 0.5)),
                                                    ),
                                                  ),
                                                OutlinedButton.icon(
                                                  onPressed: () => _confirmDisconnectDriver(
                                                    context,
                                                    driverId: row.id,
                                                    driverName: row.name,
                                                    forceSignOut: true,
                                                  ),
                                                  icon: const Icon(Icons.logout, size: 16, color: Colors.redAccent),
                                                  label: const Text('Déconnecter compte', style: TextStyle(color: Colors.redAccent)),
                                                  style: OutlinedButton.styleFrom(
                                                    side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.5)),
                                                  ),
                                                ),
                                                ElevatedButton.icon(
                                                  onPressed: () => _showPushUpdateDialog(
                                                    context,
                                                    driverId: row.id,
                                                    driverName: row.name,
                                                    sendToAll: false,
                                                    latestVersion: latestVersion,
                                                  ),
                                                  icon: const Icon(Icons.system_update, size: 16),
                                                  label: const Text('Demander MàJ (Push)'),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: AppTheme.emeraldGreen,
                                                    foregroundColor: Colors.white,
                                                  ),
                                                ),
                                                OutlinedButton.icon(
                                                  onPressed: () => _showSmsDialog(
                                                    context,
                                                    driverName: row.name,
                                                    phone: row.phone,
                                                    latestVersion: latestVersion,
                                                    playStoreUrl: playStoreUrl,
                                                    appStoreUrl: appStoreUrl,
                                                  ),
                                                  icon: const Icon(Icons.sms_outlined, size: 16, color: Colors.lightBlueAccent),
                                                  label: const Text('SMS / WhatsApp', style: TextStyle(color: Colors.lightBlueAccent)),
                                                  style: OutlinedButton.styleFrom(
                                                    side: BorderSide(color: Colors.lightBlueAccent.withValues(alpha: 0.5)),
                                                  ),
                                                ),
                                                for (final activeOrder in row.activeOrders)
                                                  if (activeOrder.isPickedUpByDriver)
                                                    ElevatedButton.icon(
                                                      onPressed: () {
                                                        showDialog<bool>(
                                                          context: context,
                                                          builder: (_) => OrderReassignmentDialog(
                                                            order: activeOrder,
                                                            currentDriverName: row.name,
                                                            currentDriverPhone: row.phone,
                                                          ),
                                                        );
                                                      },
                                                      icon: const Icon(Icons.warning_amber_rounded, size: 16),
                                                      label: Text('Réaffecter #${activeOrder.shortOrderNumber} (déjà récupérée)'),
                                                      style: ElevatedButton.styleFrom(
                                                        backgroundColor: Colors.red.shade700,
                                                        foregroundColor: Colors.white,
                                                      ),
                                                    )
                                                  else
                                                    OutlinedButton.icon(
                                                      onPressed: () {
                                                        showDialog<bool>(
                                                          context: context,
                                                          builder: (_) => OrderReassignmentDialog(
                                                            order: activeOrder,
                                                            currentDriverName: row.name,
                                                            currentDriverPhone: row.phone,
                                                          ),
                                                        );
                                                      },
                                                      icon: const Icon(Icons.swap_horiz, size: 16, color: Colors.orangeAccent),
                                                      label: Text(
                                                        'Réaffecter #${activeOrder.shortOrderNumber}',
                                                        style: const TextStyle(color: Colors.orangeAccent),
                                                      ),
                                                      style: OutlinedButton.styleFrom(
                                                        side: BorderSide(color: Colors.orangeAccent.withValues(alpha: 0.55)),
                                                      ),
                                                    ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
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
      },
    );
  }
}

class _DriverRowData {
  final String id;
  final String name;
  final String email;
  final String phone;
  final Map<String, dynamic> data;
  final bool isOnline;
  final DateTime? onlineSince;
  final DateTime? lastSeenAt;
  final DateTime? offlineAt;
  final String appVersion;
  final int? appBuild;
  final String platform;
  final bool hasPushToken;
  final bool isOutdated;
  final List<OrderModel> orders;
  final List<OrderModel> activeOrders;

  const _DriverRowData({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.data,
    required this.isOnline,
    required this.onlineSince,
    required this.lastSeenAt,
    required this.offlineAt,
    required this.appVersion,
    required this.appBuild,
    required this.platform,
    required this.hasPushToken,
    required this.isOutdated,
    required this.orders,
    required this.activeOrders,
  });
}
