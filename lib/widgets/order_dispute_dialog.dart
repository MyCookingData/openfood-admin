import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/order_dispute_service.dart';
import '../theme/app_theme.dart';

class OrderDisputeDialog extends StatefulWidget {
  final OrderModel order;
  const OrderDisputeDialog({super.key, required this.order});

  @override
  State<OrderDisputeDialog> createState() => _OrderDisputeDialogState();
}

class _OrderDisputeDialogState extends State<OrderDisputeDialog> {
  OrderFinancialState? _state;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  final _holdReasonController = TextEditingController();
  final _refundAmountController = TextEditingController();
  final _refundNoteController = TextEditingController();
  String _refundReason = 'requested_by_customer';
  bool _holdAfterRefund = true;

  final _adjustedAmountController = TextEditingController();
  final _adjustedNoteController = TextEditingController();

  String _reverseTarget = 'restaurant';
  final _reverseAmountController = TextEditingController();
  final _reverseNoteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _holdReasonController.text = widget.order.payoutHoldReason ?? '';
    _loadState();
  }

  @override
  void dispose() {
    _holdReasonController.dispose();
    _refundAmountController.dispose();
    _refundNoteController.dispose();
    _adjustedAmountController.dispose();
    _adjustedNoteController.dispose();
    _reverseAmountController.dispose();
    _reverseNoteController.dispose();
    super.dispose();
  }

  String _fmt(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';

  double? _parseEuro(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.').replaceAll('€', '').trim();
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  Future<void> _loadState() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final st = await OrderDisputeService.getFinancialState(widget.order.id);
      if (!mounted) return;
      setState(() {
        _state = st;
        _loading = false;
        _holdReasonController.text = st.payoutHoldReason;
        if (st.refundableRemainingEur > 0) {
          _refundAmountController.text = st.refundableRemainingEur.toStringAsFixed(2);
        } else {
          _refundAmountController.clear();
        }
        if (st.suggestedAdjustedRestaurantEur > 0) {
          _adjustedAmountController.text = st.suggestedAdjustedRestaurantEur.toStringAsFixed(2);
        } else {
          _adjustedAmountController.clear();
        }
        if (st.restaurantReversibleRemainingEur > 0) {
          _reverseTarget = 'restaurant';
          _reverseAmountController.text = st.restaurantReversibleRemainingEur.toStringAsFixed(2);
        } else if (st.driverReversibleRemainingEur > 0) {
          _reverseTarget = 'driver';
          _reverseAmountController.text = st.driverReversibleRemainingEur.toStringAsFixed(2);
        } else {
          _reverseAmountController.clear();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<bool> _confirm(String title, String body, {Color confirmColor = Colors.redAccent}) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: confirmColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    return res == true;
  }

  void _showMsg(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.redAccent : AppTheme.emeraldGreen,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _toggleHold(bool targetHold) async {
    setState(() => _busy = true);
    try {
      await OrderDisputeService.setHold(
        orderId: widget.order.id,
        hold: targetHold,
        reason: _holdReasonController.text.trim(),
      );
      _showMsg(targetHold ? 'Virements J+5 gelés pour litige.' : 'Gel levé sur la commande.');
      await _loadState();
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitRefund() async {
    final st = _state;
    if (st == null) return;
    final amount = _parseEuro(_refundAmountController.text);
    if (amount == null || amount <= 0 || amount > st.refundableRemainingEur + 0.001) {
      _showMsg('Saisissez un montant valide (max ${_fmt(st.refundableRemainingEur)}).', error: true);
      return;
    }
    final ok = await _confirm(
      'Confirmer le remboursement Stripe',
      'Rembourser ${_fmt(amount)} sur la carte du client pour #${widget.order.shortOrderNumber} ?'
          '${_holdAfterRefund && !st.restaurantPaid ? '\n\nLe virement J+5 restaurant sera également gelé.' : ''}',
    );
    if (!ok) return;

    setState(() => _busy = true);
    try {
      final res = await OrderDisputeService.refundCustomer(
        orderId: widget.order.id,
        amountEur: amount,
        reason: _refundReason,
        note: _refundNoteController.text.trim(),
        holdRestaurantPayout: _holdAfterRefund,
      );
      _showMsg('Remboursement Stripe effectué (${_fmt((res['refundedNowEur'] as num).toDouble())}).');
      await _loadState();
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitAdjustedTransfer() async {
    final st = _state;
    if (st == null) return;
    final amount = _parseEuro(_adjustedAmountController.text);
    if (amount == null || amount <= 0) {
      _showMsg('Saisissez un montant positif valide.', error: true);
      return;
    }
    final ok = await _confirm(
      'Virer un montant ajusté au restaurant',
      'Envoyer immédiatement ${_fmt(amount)} au restaurant (${st.restaurantStripeAccountId ?? 'compte Connect'}) '
          'et clôturer le règlement de la commande #${widget.order.shortOrderNumber} ?',
      confirmColor: AppTheme.emeraldGreen,
    );
    if (!ok) return;

    setState(() => _busy = true);
    try {
      final res = await OrderDisputeService.transferRestaurantAdjusted(
        orderId: widget.order.id,
        amountEur: amount,
        note: _adjustedNoteController.text.trim(),
      );
      _showMsg('Virement ajusté envoyé (${_fmt((res['amountEur'] as num).toDouble())}).');
      await _loadState();
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitReversal() async {
    final st = _state;
    if (st == null) return;
    final maxRev = _reverseTarget == 'restaurant'
        ? st.restaurantReversibleRemainingEur
        : st.driverReversibleRemainingEur;
    final amount = _parseEuro(_reverseAmountController.text);
    if (amount == null || amount <= 0 || amount > maxRev + 0.001) {
      _showMsg('Montant de reprise invalide (max ${_fmt(maxRev)}).', error: true);
      return;
    }
    final targetLabel = _reverseTarget == 'restaurant' ? 'au restaurant' : 'au livreur';
    final ok = await _confirm(
      'Annuler tout ou partie du transfert',
      'Reprendre ${_fmt(amount)} depuis le compte Stripe Connect envoyé $targetLabel vers le compte OpenFood ?',
    );
    if (!ok) return;

    setState(() => _busy = true);
    try {
      final res = await OrderDisputeService.reverseTransfer(
        orderId: widget.order.id,
        target: _reverseTarget,
        amountEur: amount,
        note: _reverseNoteController.text.trim(),
      );
      _showMsg('Reprise Stripe effectuée (${_fmt((res['reversedNowEur'] as num).toDouble())}).');
      await _loadState();
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    return Dialog(
      backgroundColor: AppTheme.darkBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white12),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.gavel_outlined, color: Colors.orangeAccent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Litiges, Remboursements & Transferts #${widget.order.shortOrderNumber}',
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${widget.order.restaurantName} • Total ${_fmt(widget.order.totalAmount)}',
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualiser Stripe',
                    onPressed: _busy ? null : _loadState,
                    icon: const Icon(Icons.refresh, color: Colors.white70),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
                ],
              ),
              const Divider(color: Colors.white12),
              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen)),
                )
              else if (_error != null)
                Expanded(
                  child: Center(
                    child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                  ),
                )
              else if (st != null)
                Expanded(
                  child: AbsorbPointer(
                    absorbing: _busy,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSummarySection(st),
                          const SizedBox(height: 12),
                          _buildHoldSection(st),
                          const SizedBox(height: 12),
                          _buildRefundSection(st),
                          if (!st.restaurantPaid && !st.hasLegacyTransferData && st.piStatus == 'succeeded') ...[
                            const SizedBox(height: 12),
                            _buildAdjustedTransferSection(st),
                          ],
                          if (st.restaurantReversibleRemainingEur > 0 || st.driverReversibleRemainingEur > 0) ...[
                            const SizedBox(height: 12),
                            _buildReversalSection(st),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionBox({required String title, required Color borderColor, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: borderColor, fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildSummarySection(OrderFinancialState st) {
    return _sectionBox(
      title: 'État financier Stripe en direct',
      borderColor: st.disputed || st.payoutHold ? Colors.redAccent : Colors.lightBlueAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kv('Paiement Stripe', '${st.piStatus}${st.hasLegacyTransferData ? ' (ancien Destination Charge)' : ''}'),
          _kv('Encaissé / Remboursé', '${_fmt(st.amountReceivedEur)} / ${_fmt(st.amountRefundedEur)}'),
          _kv('Restant remboursable', _fmt(st.refundableRemainingEur)),
          _kv(
            'Part Restaurant (produits ${st.platformCommissionPercent.toStringAsFixed(0)} % comm.)',
            st.restaurantPaid
                ? 'Viré (${_fmt(st.restaurantTransferredEur)} • repris ${_fmt(st.restaurantReversedEur)})'
                : (st.restaurantStripeTransferId != null && st.restaurantStripeTransferId!.isNotEmpty)
                    ? 'Séquestre Stripe J+5 : ${_fmt(st.restaurantTransferredEur - st.restaurantReversedEur)} (isolé • repris ${_fmt(st.restaurantReversedEur)})'
                    : 'Prévu J+5 : ${_fmt(st.restaurantDefaultEur)} (${st.restaurantTransferStatus ?? 'en attente'})',
          ),
          _kv(
            'Part Livreur',
            st.driverPaid
                ? 'Viré (${_fmt(st.driverTransferredEur)} • repris ${_fmt(st.driverReversedEur)})'
                : 'Prévu : ${_fmt(st.driverDefaultEur)} (${st.driverTransferStatus ?? 'non viré'})',
          ),
          if (st.disputed)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'ALERTE : Contestation bancaire (Dispute) détectée sur Stripe !',
                style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHoldSection(OrderFinancialState st) {
    return _sectionBox(
      title: '1. Litige SAV / Gel du virement J+5',
      borderColor: st.payoutHold ? Colors.redAccent : Colors.orangeAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _holdReasonController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Motif du litige / gel (optionnel)',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.orangeAccent)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: st.payoutHold ? () => _toggleHold(false) : () => _toggleHold(true),
                  icon: Icon(st.payoutHold ? Icons.lock_open : Icons.pause_circle_outline, size: 17, color: Colors.white),
                  label: Text(
                    st.payoutHold ? 'Lever le gel (réactiver J+5)' : 'Mettre en litige (Geler J+5)',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: st.payoutHold ? AppTheme.emeraldGreen : Colors.orangeAccent,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRefundSection(OrderFinancialState st) {
    final canRefund = st.hasLivePaymentIntent && st.piStatus == 'succeeded' && st.refundableRemainingEur > 0;
    return _sectionBox(
      title: '2. Rembourser le client sur Stripe (total ou partiel)',
      borderColor: Colors.redAccent,
      child: canRefund
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: Text('Total (${_fmt(st.refundableRemainingEur)})', style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _refundAmountController.text = st.refundableRemainingEur.toStringAsFixed(2)),
                    ),
                    if (st.foodAmountEur > 0 && st.foodAmountEur <= st.refundableRemainingEur)
                      ActionChip(
                        label: Text('Produits (${_fmt(st.foodAmountEur)})', style: const TextStyle(fontSize: 11)),
                        onPressed: () => setState(() => _refundAmountController.text = st.foodAmountEur.toStringAsFixed(2)),
                      ),
                    if (st.deliveryFeeEur > 0 && st.deliveryFeeEur <= st.refundableRemainingEur)
                      ActionChip(
                        label: Text('Livraison (${_fmt(st.deliveryFeeEur)})', style: const TextStyle(fontSize: 11)),
                        onPressed: () => setState(() => _refundAmountController.text = st.deliveryFeeEur.toStringAsFixed(2)),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _refundAmountController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: 'Montant € *',
                          labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
                          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                          focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.redAccent)),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _refundReason,
                        dropdownColor: AppTheme.lighterDarkBackground,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'Motif Stripe',
                          labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
                          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'requested_by_customer', child: Text('Demande client')),
                          DropdownMenuItem(value: 'duplicate', child: Text('Doublon')),
                          DropdownMenuItem(value: 'fraudulent', child: Text('Fraude')),
                        ],
                        onChanged: (v) => setState(() => _refundReason = v ?? 'requested_by_customer'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _refundNoteController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Note interne (ex: plat manquant, retard)',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    isDense: true,
                  ),
                ),
                if (!st.restaurantPaid)
                  CheckboxListTile(
                    value: _holdAfterRefund,
                    onChanged: (v) => setState(() => _holdAfterRefund = v ?? true),
                    title: const Text(
                      'Geler le virement J+5 restaurant après remboursement',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeColor: AppTheme.emeraldGreen,
                  ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: _submitRefund,
                  icon: const Icon(Icons.undo, size: 17, color: Colors.white),
                  label: const Text('Exécuter le remboursement Stripe', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ],
            )
          : Text(
              st.refundableRemainingEur <= 0 && st.amountRefundedEur > 0
                  ? 'Commande déjà remboursée en totalité (${_fmt(st.amountRefundedEur)}).'
                  : 'Aucun montant encaissé remboursable (statut Stripe : ${st.piStatus}).',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
    );
  }

  Widget _buildAdjustedTransferSection(OrderFinancialState st) {
    return _sectionBox(
      title: '3. Virer un montant ajusté au restaurant',
      borderColor: AppTheme.emeraldGreen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Suggéré après remboursement : ${_fmt(st.suggestedAdjustedRestaurantEur)} '
            '(utilisable après un remboursement partiel ou pour débloquer manuellement).',
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _adjustedAmountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Montant ajusté à virer € *',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _adjustedNoteController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Motif (optionnel)',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: st.restaurantHasStripeAccount ? _submitAdjustedTransfer : null,
            icon: const Icon(Icons.send_outlined, size: 17, color: Colors.white),
            label: Text(
              st.restaurantHasStripeAccount
                  ? 'Virer ce montant ajusté au restaurant'
                  : 'Restaurant sans compte Stripe Connect',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emeraldGreen,
              padding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReversalSection(OrderFinancialState st) {
    return _sectionBox(
      title: '4. Annuler / Reprendre un transfert déjà envoyé (Reversal)',
      borderColor: Colors.amberAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _reverseTarget,
            dropdownColor: AppTheme.lighterDarkBackground,
            style: const TextStyle(color: Colors.white, fontSize: 12.5),
            decoration: const InputDecoration(
              labelText: 'Transfert à reprendre',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              isDense: true,
            ),
            items: [
              if (st.restaurantReversibleRemainingEur > 0)
                DropdownMenuItem(
                  value: 'restaurant',
                  child: Text('Restaurant (dispo ${_fmt(st.restaurantReversibleRemainingEur)})'),
                ),
              if (st.driverReversibleRemainingEur > 0)
                DropdownMenuItem(
                  value: 'driver',
                  child: Text('Livreur (dispo ${_fmt(st.driverReversibleRemainingEur)})'),
                ),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _reverseTarget = v;
                final maxVal = v == 'restaurant'
                    ? st.restaurantReversibleRemainingEur
                    : st.driverReversibleRemainingEur;
                _reverseAmountController.text = maxVal.toStringAsFixed(2);
              });
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _reverseAmountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Montant à reprendre € *',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _reverseNoteController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Motif (ex: erreur livreur / réclamation)',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _submitReversal,
            icon: const Icon(Icons.replay, size: 17, color: Colors.black),
            label: const Text(
              'Reprendre sur le compte partenaire (Reversal)',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amberAccent,
              padding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
