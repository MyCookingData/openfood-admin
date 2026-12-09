import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/driver_admin_service.dart';
import '../theme/app_theme.dart';

class _CandidateDriver {
  final String id;
  final String name;
  final String phone;
  final bool isOnline;
  final bool hasPushToken;
  final int activeOrderCount;

  const _CandidateDriver({
    required this.id,
    required this.name,
    required this.phone,
    required this.isOnline,
    required this.hasPushToken,
    required this.activeOrderCount,
  });
}

/// Dialogue Admin pour réaffecter une livraison (avant ou après prise en charge au restaurant)
/// ou pour assigner directement un livreur à une commande prête.
class OrderReassignmentDialog extends StatefulWidget {
  final OrderModel order;
  final String? currentDriverName;
  final String? currentDriverPhone;

  const OrderReassignmentDialog({
    super.key,
    required this.order,
    this.currentDriverName,
    this.currentDriverPhone,
  });

  @override
  State<OrderReassignmentDialog> createState() =>
      _OrderReassignmentDialogState();
}

class _OrderReassignmentDialogState extends State<OrderReassignmentDialog> {
  late final DeliveryReassignmentStage _stage;
  late DeliveryReassignmentMode _mode;
  final TextEditingController _reasonCtrl = TextEditingController();
  late final Stream<QuerySnapshot> _driversStream;
  late final Stream<QuerySnapshot> _activeOrdersStream;

  String? _selectedDriverId;
  String? _selectedDriverName;
  String? _selectedDriverPhone;
  bool _notifyDrivers = true;
  bool _confirmedAfterPickup = false;
  bool _submitting = false;

  bool get _isAfterPickup => _stage == DeliveryReassignmentStage.afterPickup;
  bool get _isInitialAssign =>
      _stage == DeliveryReassignmentStage.unassignedReady;

  @override
  void initState() {
    super.initState();
    _stage = DeliveryReassignmentHelper.resolveStage(widget.order);
    _mode = _isInitialAssign
        ? DeliveryReassignmentMode.directDriver
        : DeliveryReassignmentMode.returnToPool;
    _driversStream = FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'livreur')
        .snapshots();
    _activeOrdersStream = FirebaseFirestore.instance
        .collection('orders')
        .where('status', isEqualTo: 2)
        .snapshots();
    _reasonCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  String get _resolvedDriverName {
    final fromArg = (widget.currentDriverName ?? '').trim();
    if (fromArg.isNotEmpty) return fromArg;
    final fromOrder = (widget.order.driverName ?? '').trim();
    if (fromOrder.isNotEmpty) return fromOrder;
    return 'Livreur actuel';
  }

  String get _resolvedDriverPhone {
    final fromArg = (widget.currentDriverPhone ?? '').trim();
    if (fromArg.isNotEmpty) return fromArg;
    return (widget.order.driverPhone ?? '').trim();
  }

  bool get _canSubmit {
    if (_submitting) return false;
    if (_stage == DeliveryReassignmentStage.notEligible) return false;
    if (_mode == DeliveryReassignmentMode.directDriver &&
        (_selectedDriverId == null || _selectedDriverId!.isEmpty)) {
      return false;
    }
    if (_isAfterPickup) {
      if (!_confirmedAfterPickup) return false;
      if (_reasonCtrl.text.trim().isEmpty) return false;
    }
    return true;
  }

  bool _hasFcmToken(Map<String, dynamic> data) {
    final primary = (data['fcmToken'] ?? '').toString().trim();
    if (primary.isNotEmpty) return true;
    final list = data['fcmTokens'];
    return list is List && list.any((e) => e.toString().trim().isNotEmpty);
  }

  String _buildContactMessage() {
    final shortId = widget.order.shortOrderNumber;
    return 'Bonjour $_resolvedDriverName,\n'
        'Concernant la commande #$shortId (${widget.order.restaurantName}) : '
        'nous devons réaffecter la livraison. Merci de nous répondre ou nous appeler rapidement.';
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() => _submitting = true);
    try {
      final result = await DriverAdminService.reassignDelivery(
        orderId: widget.order.id,
        mode: _mode,
        confirmedAfterPickupWarning: _confirmedAfterPickup,
        reason: _reasonCtrl.text.trim(),
        newDriverId: _selectedDriverId,
        newDriverName: _selectedDriverName,
        newDriverPhone: _selectedDriverPhone,
        notifyDrivers: _notifyDrivers,
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);

      final String msg;
      if (result.mode == DeliveryReassignmentMode.returnToPool) {
        msg = result.afterPickup
            ? '⚠️ Livraison #${widget.order.shortOrderNumber} retirée (après prise en charge) et remise en libre-service.'
            : 'Livraison #${widget.order.shortOrderNumber} remise en libre-service pour les livreurs.';
      } else {
        final targetName = result.newDriverName ?? 'nouveau livreur';
        msg = result.afterPickup
            ? '⚠️ Livraison #${widget.order.shortOrderNumber} réaffectée à $targetName (après prise en charge).'
            : 'Livraison #${widget.order.shortOrderNumber} affectée à $targetName.';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor:
              result.afterPickup ? Colors.red.shade700 : AppTheme.emeraldGreen,
          duration: const Duration(seconds: 4),
        ),
      );
    } on DeliveryPickupStateChangedException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop(false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Erreur réaffectation : ${e.toString().replaceFirst('Exception: ', '')}',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final shortId = order.shortOrderNumber;
    final Color accentColor = _isAfterPickup
        ? Colors.redAccent
        : (_isInitialAssign ? AppTheme.emeraldGreen : Colors.orangeAccent);

    return AlertDialog(
      backgroundColor: AppTheme.lighterDarkBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: _isAfterPickup ? Colors.redAccent : Colors.white24,
          width: _isAfterPickup ? 1.6 : 1.0,
        ),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _isAfterPickup
                  ? Icons.warning_amber_rounded
                  : (_isInitialAssign
                      ? Icons.person_add_alt_1
                      : Icons.swap_horiz),
              color: accentColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isAfterPickup
                      ? 'Réaffecter après prise en charge (#$shortId)'
                      : (_isInitialAssign
                          ? 'Affecter un livreur (#$shortId)'
                          : 'Réaffecter la livraison (#$shortId)'),
                  style: TextStyle(
                    color: _isAfterPickup ? Colors.red.shade200 : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16.5,
                  ),
                ),
                Text(
                  '${order.restaurantName} → ${order.deliveryAddress ?? 'Client'}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isAfterPickup)
                _buildAfterPickupWarningBox()
              else if (!_isInitialAssign)
                _buildBeforePickupInfoBox(),
              const SizedBox(height: 14),
              if (!_isInitialAssign) ...[
                const Text(
                  'Action souhaitée',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildModeOption(
                        mode: DeliveryReassignmentMode.returnToPool,
                        icon: Icons.groups_outlined,
                        title: 'Libre-service',
                        subtitle: 'Libérer pour tous les livreurs',
                        accentColor: accentColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildModeOption(
                        mode: DeliveryReassignmentMode.directDriver,
                        icon: Icons.person_search_outlined,
                        title: 'Choisir un livreur',
                        subtitle: 'Affectation directe ciblée',
                        accentColor: accentColor,
                      ),
                    ),
                  ],
                ),
                if (_mode == DeliveryReassignmentMode.returnToPool &&
                    order.status != 2)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Note : la commande est actuellement au statut ${order.status} (pas encore En Route). Elle réapparaîtra aux livreurs dès que le statut passera à 2.',
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
              ],
              if (_mode == DeliveryReassignmentMode.directDriver) ...[
                const Text(
                  'Sélectionner le nouveau livreur',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                _buildDriverSelector(),
                const SizedBox(height: 14),
              ],
              TextField(
                controller: _reasonCtrl,
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: _isAfterPickup
                      ? 'Motif de la réaffectation après récupération * (obligatoire)'
                      : 'Motif / consigne (optionnel)',
                  hintText: _isAfterPickup
                      ? 'Ex: Panne véhicule, transfert physique du sac au livreur suivant...'
                      : 'Ex: Livreur indisponible, délai d’attente trop long...',
                  hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                  labelStyle: TextStyle(
                    color: _isAfterPickup
                        ? Colors.red.shade200
                        : Colors.white54,
                    fontSize: 12.5,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: _isAfterPickup
                          ? Colors.redAccent.withValues(alpha: 0.7)
                          : Colors.white24,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: accentColor),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeThumbColor: AppTheme.emeraldGreen,
                value: _notifyDrivers,
                onChanged: _submitting
                    ? null
                    : (val) => setState(() => _notifyDrivers = val),
                title: const Text(
                  'Envoyer une notification Push aux livreurs concernés',
                  style: TextStyle(color: Colors.white, fontSize: 12.5),
                ),
                subtitle: Text(
                  _mode == DeliveryReassignmentMode.returnToPool
                      ? 'Alerte le livreur retiré et les livreurs en ligne'
                      : 'Alerte l’ancien livreur, le nouveau livreur et le client',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              if (_isAfterPickup) ...[
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.red.shade900.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.65),
                    ),
                  ),
                  child: CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: Colors.red.shade700,
                    checkColor: Colors.white,
                    value: _confirmedAfterPickup,
                    onChanged: _submitting
                        ? null
                        : (val) => setState(
                              () => _confirmedAfterPickup = val ?? false,
                            ),
                    title: const Text(
                      'Je confirme avoir vérifié la situation avec le livreur actuel et je force la réaffectation après prise en charge.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              if (order.reassignmentHistory.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildHistorySection(order.reassignmentHistory),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
        ),
        ElevatedButton.icon(
          onPressed: _canSubmit ? _submit : null,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  _isAfterPickup
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                  size: 17,
                ),
          label: Text(
            _isAfterPickup
                ? 'Confirmer la réaffectation (forcer)'
                : (_isInitialAssign
                    ? 'Affecter ce livreur'
                    : 'Réaffecter la livraison'),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _isAfterPickup
                ? Colors.red.shade700
                : (_isInitialAssign
                    ? AppTheme.emeraldGreen
                    : Colors.orange.shade700),
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.white12,
            disabledForegroundColor: Colors.white38,
          ),
        ),
      ],
    );
  }

  Widget _buildBeforePickupInfoBox() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: Colors.orangeAccent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Avant récupération au restaurant — $_resolvedDriverName n’a pas encore confirmé avoir emporté la commande.',
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAfterPickupWarningBox() {
    final pickedTime = widget.order.pickedUpAt != null
        ? DateFormat('HH:mm').format(widget.order.pickedUpAt!)
        : 'récemment';
    final phone = _resolvedDriverPhone;

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.red.shade900.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent, width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.report_problem, color: Colors.redAccent, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ATTENTION — COMMANDE DÉJÀ RÉCUPÉRÉE AU RESTAURANT',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$_resolvedDriverName${phone.isNotEmpty ? ' ($phone)' : ''} a déjà pris en charge cette commande au restaurant à $pickedTime. '
            'La réaffecter maintenant retirera immédiatement la course de son application alors qu’il a physiquement le colis. '
            'Contactez le livreur actuel et le restaurant pour coordonner la remise des plats et éviter une perte ou double livraison.',
            style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.35),
          ),
          if (phone.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => DriverAdminService.openWhatsAppComposer(
                    phone,
                    _buildContactMessage(),
                  ),
                  icon: const Icon(
                    Icons.chat_bubble_outline,
                    size: 14,
                    color: AppTheme.emeraldGreen,
                  ),
                  label: const Text(
                    'WhatsApp livreur',
                    style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 11.5),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: AppTheme.emeraldGreen.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => DriverAdminService.openSmsComposer(
                    phone,
                    _buildContactMessage(),
                  ),
                  icon: const Icon(
                    Icons.sms_outlined,
                    size: 14,
                    color: Colors.lightBlueAccent,
                  ),
                  label: const Text(
                    'SMS livreur',
                    style: TextStyle(color: Colors.lightBlueAccent, fontSize: 11.5),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: Colors.lightBlueAccent.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeOption({
    required DeliveryReassignmentMode mode,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accentColor,
  }) {
    final bool selected = _mode == mode;
    return InkWell(
      onTap: _submitting ? null : () => setState(() => _mode = mode),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accentColor : Colors.white24,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? accentColor : Colors.white60, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDriverSelector() {
    final currentDriverId = (widget.order.driverId ?? '').trim();

    return StreamBuilder<QuerySnapshot>(
      stream: _driversStream,
      builder: (context, driversSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: _activeOrdersStream,
          builder: (context, ordersSnap) {
            if (driversSnap.connectionState == ConnectionState.waiting &&
                !driversSnap.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
                ),
              );
            }

            final Map<String, int> activeByDriver = {};
            for (final doc in ordersSnap.data?.docs ?? const []) {
              final d = doc.data() as Map<String, dynamic>;
              final dId = (d['driverId'] ?? d['livreurId'] ?? '').toString().trim();
              if (dId.isNotEmpty) {
                activeByDriver[dId] = (activeByDriver[dId] ?? 0) + 1;
              }
            }

            final candidates = <_CandidateDriver>[];
            for (final doc in driversSnap.data?.docs ?? const []) {
              if (doc.id == currentDriverId) continue;
              final d = doc.data() as Map<String, dynamic>;
              final name = (d['name'] ?? '').toString().trim().isNotEmpty
                  ? d['name'].toString().trim()
                  : ((d['email'] ?? 'Livreur').toString());
              final phone = (d['phone'] ?? d['phoneNumber'] ?? '').toString().trim();
              candidates.add(
                _CandidateDriver(
                  id: doc.id,
                  name: name,
                  phone: phone,
                  isOnline: d['isOnline'] == true,
                  hasPushToken: _hasFcmToken(d),
                  activeOrderCount: activeByDriver[doc.id] ?? 0,
                ),
              );
            }

            candidates.sort((a, b) {
              if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
              if (a.activeOrderCount != b.activeOrderCount) {
                return a.activeOrderCount.compareTo(b.activeOrderCount);
              }
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });

            if (candidates.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Text(
                  'Aucun autre compte livreur disponible.',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              );
            }

            return Container(
              constraints: const BoxConstraints(maxHeight: 200),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: candidates.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Colors.white10),
                itemBuilder: (context, idx) {
                  final c = candidates[idx];
                  final selected = _selectedDriverId == c.id;
                  return ListTile(
                    dense: true,
                    selected: selected,
                    selectedTileColor: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                    onTap: _submitting
                        ? null
                        : () {
                            setState(() {
                              _selectedDriverId = c.id;
                              _selectedDriverName = c.name;
                              _selectedDriverPhone = c.phone;
                            });
                          },
                    leading: Icon(
                      Icons.circle,
                      size: 11,
                      color: c.isOnline ? AppTheme.emeraldGreen : Colors.white30,
                    ),
                    title: Text(
                      c.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${c.isOnline ? 'En ligne' : 'Hors ligne'}${c.phone.isNotEmpty ? ' • ${c.phone}' : ''}${c.activeOrderCount > 0 ? ' • ${c.activeOrderCount} course(s)' : ' • Libre'}',
                      style: TextStyle(
                        color: c.isOnline ? Colors.white70 : Colors.white38,
                        fontSize: 11,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (c.hasPushToken)
                          const Tooltip(
                            message: 'Push actif',
                            child: Icon(
                              Icons.notifications_active_outlined,
                              size: 14,
                              color: AppTheme.emeraldGreen,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 18,
                          color: selected ? AppTheme.emeraldGreen : Colors.white38,
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHistorySection(List<Map<String, dynamic>> history) {
    final reversed = history.reversed.take(4).toList();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Historique réaffectations (${history.length})',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          for (final item in reversed) ...[
            Builder(
              builder: (_) {
                final rawTs = item['reassignedAt'];
                DateTime? dt;
                if (rawTs is Timestamp) dt = rawTs.toDate();
                final timeStr =
                    dt != null ? DateFormat('dd/MM HH:mm').format(dt) : '-';
                final prev =
                    (item['previousDriverName'] ?? 'Libre').toString();
                final next = (item['newDriverName'] ?? 'Libre-service').toString();
                final after = item['afterPickup'] == true;
                final reason = (item['reason'] ?? '').toString().trim();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $timeStr : $prev → $next${after ? ' [APRÈS RÉCUP.]' : ''}${reason.isNotEmpty ? ' — $reason' : ''}',
                    style: TextStyle(
                      color: after ? Colors.red.shade200 : Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
