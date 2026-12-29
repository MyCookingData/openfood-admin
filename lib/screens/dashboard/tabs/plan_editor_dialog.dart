import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/restaurant_plans_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/restaurant_plan_badge.dart';

class PlanEditorDialog extends StatefulWidget {
  final RestaurantPlanModel? initialPlan;
  final int assignedRestaurantsCount;
  final int unassignedRestaurantsCount;
  final int nextSortOrder;

  const PlanEditorDialog({
    super.key,
    this.initialPlan,
    this.assignedRestaurantsCount = 0,
    this.unassignedRestaurantsCount = 0,
    this.nextSortOrder = 0,
  });

  static Future<bool?> show(
    BuildContext context, {
    RestaurantPlanModel? initialPlan,
    int assignedRestaurantsCount = 0,
    int unassignedRestaurantsCount = 0,
    int nextSortOrder = 0,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PlanEditorDialog(
        initialPlan: initialPlan,
        assignedRestaurantsCount: assignedRestaurantsCount,
        unassignedRestaurantsCount: unassignedRestaurantsCount,
        nextSortOrder: nextSortOrder,
      ),
    );
  }

  @override
  State<PlanEditorDialog> createState() => _PlanEditorDialogState();
}

class _PlanEditorDialogState extends State<PlanEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _badgeLabelCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _sortOrderCtrl;
  late final TextEditingController _subPriceCtrl;
  late final TextEditingController _commPctCtrl;
  late final TextEditingController _commFixedCtrl;
  late final TextEditingController _priorityCtrl;
  late final TextEditingController _commLevelCtrl;
  late final TextEditingController _postsCtrl;
  late final TextEditingController _pushCtrl;
  late final TextEditingController _commDetailsCtrl;
  final TextEditingController _newPerkCtrl = TextEditingController();

  late String _colorHex;
  late String _iconKey;
  late String _billingCycle;
  late String _feeShareMode;
  late String _stripeFeeMode;
  late bool _restaurantReceivesDeliveryFee;
  late bool _featuredInApp;
  late bool _isActive;
  late bool _isDefault;
  late List<String> _customPerks;
  bool _propagateToAssigned = false;
  bool _propagateToUnassignedDefault = true;
  bool _saving = false;

  bool get _isEditing => widget.initialPlan != null && widget.initialPlan!.id.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final p = widget.initialPlan;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _badgeLabelCtrl = TextEditingController(text: p?.badgeLabel ?? '');
    _descCtrl = TextEditingController(text: p?.description ?? '');
    _sortOrderCtrl =
        TextEditingController(text: (p?.sortOrder ?? widget.nextSortOrder).toString());
    _subPriceCtrl = TextEditingController(
      text: p == null
          ? '0'
          : (p.monthlySubscriptionPrice % 1 == 0
              ? p.monthlySubscriptionPrice.toInt().toString()
              : p.monthlySubscriptionPrice.toStringAsFixed(2)),
    );
    _commPctCtrl = TextEditingController(
      text: p == null
          ? '22'
          : (p.platformCommissionPercent % 1 == 0
              ? p.platformCommissionPercent.toInt().toString()
              : p.platformCommissionPercent.toStringAsFixed(2)),
    );
    _commFixedCtrl = TextEditingController(
      text: p == null || p.platformCommissionFixed == 0
          ? '0'
          : p.platformCommissionFixed.toStringAsFixed(2),
    );
    _priorityCtrl = TextEditingController(text: (p?.highlightPriority ?? 0).toString());
    _commLevelCtrl = TextEditingController(text: p?.communicationLevel ?? '');
    _postsCtrl =
        TextEditingController(text: (p?.communicationPostsPerMonth ?? 0).toString());
    _pushCtrl =
        TextEditingController(text: (p?.communicationPushPerMonth ?? 0).toString());
    _commDetailsCtrl = TextEditingController(text: p?.communicationDetails ?? '');

    _colorHex = p?.badgeColorHex ?? PlanBadgeColors.emerald;
    _iconKey = p?.badgeIconKey ?? PlanBadgeIcons.star;
    _billingCycle = p?.billingCycle ?? PlanBillingCycles.monthly;
    _feeShareMode = p?.feeShareMode ?? FeeShareModes.commission;
    _stripeFeeMode = p?.stripeFeeMode ?? StripeFeeModes.platform;
    _restaurantReceivesDeliveryFee = p?.restaurantReceivesDeliveryFee ?? false;
    _featuredInApp = p?.featuredInApp ?? false;
    _isActive = p?.isActive ?? true;
    _isDefault = p?.isDefault ?? false;
    _customPerks = List<String>.from(p?.customPerks ?? const []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _badgeLabelCtrl.dispose();
    _descCtrl.dispose();
    _sortOrderCtrl.dispose();
    _subPriceCtrl.dispose();
    _commPctCtrl.dispose();
    _commFixedCtrl.dispose();
    _priorityCtrl.dispose();
    _commLevelCtrl.dispose();
    _postsCtrl.dispose();
    _pushCtrl.dispose();
    _commDetailsCtrl.dispose();
    _newPerkCtrl.dispose();
    super.dispose();
  }

  double _parseDouble(TextEditingController c, {double fallback = 0.0}) {
    final cleaned = c.text.trim().replaceAll(',', '.');
    return double.tryParse(cleaned) ?? fallback;
  }

  int _parseInt(TextEditingController c, {int fallback = 0}) {
    return int.tryParse(c.text.trim()) ?? fallback;
  }

  void _addPerk() {
    final text = _newPerkCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _customPerks.add(text);
      _newPerkCtrl.clear();
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _showError('Le nom du palier est obligatoire.');
      return;
    }

    final pct = _parseDouble(_commPctCtrl, fallback: -1);
    if (pct < 0 || pct > 100) {
      _showError('La commission (%) doit être comprise entre 0 et 100.');
      return;
    }

    final fixed = _parseDouble(_commFixedCtrl, fallback: -1);
    if (fixed < 0) {
      _showError('La commission fixe (€) doit être >= 0.');
      return;
    }

    final subPrice = _parseDouble(_subPriceCtrl, fallback: -1);
    if (subPrice < 0) {
      _showError('Le prix d\'abonnement (€) doit être >= 0.');
      return;
    }

    final priority = _parseInt(_priorityCtrl, fallback: 0).clamp(0, 100);
    final sortOrder = _parseInt(_sortOrderCtrl, fallback: 0);
    final posts = _parseInt(_postsCtrl, fallback: 0).clamp(0, 999);
    final push = _parseInt(_pushCtrl, fallback: 0).clamp(0, 999);

    final plan = RestaurantPlanModel(
      id: _isEditing ? widget.initialPlan!.id : '',
      name: name,
      description: _descCtrl.text.trim(),
      badgeLabel: _badgeLabelCtrl.text.trim().isNotEmpty
          ? _badgeLabelCtrl.text.trim()
          : name,
      badgeColorHex: _colorHex,
      badgeIconKey: _iconKey,
      sortOrder: sortOrder,
      isActive: _isActive,
      isDefault: _isDefault,
      feeShareMode: _feeShareMode,
      platformCommissionPercent: RestaurantFeeShareRule.sanitizePercent(pct),
      platformCommissionFixed: RestaurantFeeShareRule.sanitizeFixed(fixed),
      stripeFeeMode: _stripeFeeMode,
      restaurantReceivesDeliveryFee: _restaurantReceivesDeliveryFee,
      monthlySubscriptionPrice: RestaurantFeeShareHelper.roundCurrency(subPrice),
      billingCycle: _billingCycle,
      highlightPriority: priority,
      featuredInApp: _featuredInApp,
      communicationLevel: _commLevelCtrl.text.trim(),
      communicationPostsPerMonth: posts,
      communicationPushPerMonth: push,
      communicationDetails: _commDetailsCtrl.text.trim(),
      customPerks: _customPerks,
    );

    setState(() => _saving = true);
    try {
      final propagated = await RestaurantPlansService.savePlan(
        plan,
        isNew: !_isEditing,
        propagateToAssignedRestaurants: _propagateToAssigned,
        propagateToUnassignedDefaultRestaurants:
            _isDefault && _propagateToUnassignedDefault,
      );
      if (mounted) {
        final didPropagate =
            (_propagateToAssigned || (_isDefault && _propagateToUnassignedDefault)) &&
                propagated > 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.emeraldGreen,
            content: Text(
              didPropagate
                  ? 'Palier « ${plan.name} » enregistré et appliqué à $propagated restaurant(s).'
                  : 'Palier « ${plan.name} » enregistré.',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      _showError('Erreur lors de l\'enregistrement : $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.redAccent),
    );
  }

  InputDecoration _inputDec(String label, {String? suffix, String? helper}) {
    return InputDecoration(
      labelText: label,
      helperText: helper,
      helperStyle: const TextStyle(color: Colors.white54, fontSize: 11),
      suffixText: suffix,
      suffixStyle: const TextStyle(
        color: AppTheme.emeraldGreen,
        fontWeight: FontWeight.bold,
      ),
      labelStyle: const TextStyle(color: Colors.white60),
      enabledBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: Colors.white24),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppTheme.emeraldGreen),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
  }

  Widget _sectionHeader(IconData icon, String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.emeraldGreen, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14.5,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _statusTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewBadgeLabel = _badgeLabelCtrl.text.trim().isNotEmpty
        ? _badgeLabelCtrl.text.trim()
        : (_nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Palier');

    final previewRule = RestaurantFeeShareRule(
      feeShareMode: _feeShareMode,
      platformCommissionPercent:
          RestaurantFeeShareRule.sanitizePercent(_parseDouble(_commPctCtrl)),
      platformCommissionFixed:
          RestaurantFeeShareRule.sanitizeFixed(_parseDouble(_commFixedCtrl)),
      stripeFeeMode: _stripeFeeMode,
      restaurantReceivesDeliveryFee: _restaurantReceivesDeliveryFee,
    );
    final breakdown = RestaurantFeeShareHelper.calculateBreakdown(
      totalAmount: 29.75,
      foodAmount: 25.00,
      deliveryFee: 3.50,
      rule: previewRule,
    );

    return Dialog(
      backgroundColor: const Color(0xFF131B16),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white12),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 820),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.workspace_premium_rounded,
                    color: AppTheme.emeraldGreen,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isEditing
                          ? 'Modifier le palier « ${widget.initialPlan!.name} »'
                          : 'Créer un nouveau palier',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            // Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Live badge preview
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Aperçu du badge restaurateur',
                                style: TextStyle(color: Colors.white54, fontSize: 11.5),
                              ),
                              const SizedBox(height: 6),
                              RestaurantPlanBadge(
                                label: previewBadgeLabel,
                                colorHex: _colorHex,
                                iconKey: _iconKey,
                              ),
                            ],
                          ),
                          Text(
                            RestaurantPlanHelper.formatPriceLabelFr(
                              _parseDouble(_subPriceCtrl),
                              _billingCycle,
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Identité & Badge
                    _sectionHeader(Icons.badge_outlined, 'Identité & Apparence du badge'),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _nameCtrl,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Nom du palier *'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _badgeLabelCtrl,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Texte du badge'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _sortOrderCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Ordre'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descCtrl,
                      maxLines: 2,
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDec('Description courte'),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Couleur du badge',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: PlanBadgeColors.all.map((hex) {
                        final selected = _colorHex.toUpperCase() == hex.toUpperCase();
                        final c = planBadgeColor(hex);
                        return InkWell(
                          onTap: () => setState(() => _colorHex = hex),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? Colors.white : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: selected
                                ? const Icon(Icons.check, color: Colors.white, size: 16)
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Icône du badge',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: PlanBadgeIcons.all.map((key) {
                        final selected = _iconKey == key;
                        return ChoiceChip(
                          avatar: Icon(
                            planBadgeIconData(key),
                            size: 16,
                            color: selected ? planBadgeColor(_colorHex) : Colors.white60,
                          ),
                          label: Text(planBadgeIconLabel(key)),
                          selected: selected,
                          selectedColor: planBadgeColor(_colorHex).withValues(alpha: 0.2),
                          backgroundColor: Colors.white10,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : Colors.white70,
                            fontSize: 12,
                          ),
                          side: BorderSide(
                            color: selected
                                ? planBadgeColor(_colorHex)
                                : Colors.white24,
                          ),
                          onSelected: (_) => setState(() => _iconKey = key),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 20,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: _isActive,
                              activeThumbColor: AppTheme.emeraldGreen,
                              onChanged: (v) => setState(() => _isActive = v),
                            ),
                            const Text('Palier actif', style: TextStyle(color: Colors.white70)),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: _isDefault,
                              activeThumbColor: AppTheme.emeraldGreen,
                              onChanged: (v) => setState(() => _isDefault = v),
                            ),
                            const Text(
                              'Palier par défaut',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Appliquée automatiquement à tous les restaurants sans formule spécifique sélectionnée.',
                        style: TextStyle(color: Colors.white54, fontSize: 11.5),
                      ),
                    ),

                    const Divider(color: Colors.white12, height: 28),

                    // Taxes & Frais (ACTIF)
                    _sectionHeader(
                      Icons.account_balance_wallet_outlined,
                      'Taxes, Commissions & Abonnement',
                      trailing: _statusTag('ACTIF', AppTheme.emeraldGreen),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _subPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Prix abonnement (€)', suffix: '€'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _billingCycle,
                            dropdownColor: AppTheme.darkBackground,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Cycle de facturation'),
                            items: const [
                              DropdownMenuItem(
                                value: PlanBillingCycles.monthly,
                                child: Text('Mensuel'),
                              ),
                              DropdownMenuItem(
                                value: PlanBillingCycles.yearly,
                                child: Text('Annuel'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _billingCycle = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _feeShareMode,
                      isExpanded: true,
                      dropdownColor: AppTheme.darkBackground,
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDec('Mode de calcul de la commission'),
                      items: const [
                        DropdownMenuItem(
                          value: FeeShareModes.commission,
                          child: Text('Commission OpenFood (% + fixe) sur le panier'),
                        ),
                        DropdownMenuItem(
                          value: FeeShareModes.foodOnly,
                          child: Text('0 % commission (100 % panier au restaurant)'),
                        ),
                        DropdownMenuItem(
                          value: FeeShareModes.fullTotal,
                          child: Text('100 % du total commande au restaurant'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _feeShareMode = v);
                      },
                    ),
                    if (_feeShareMode == FeeShareModes.commission) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _commPctCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(color: Colors.white),
                              decoration: _inputDec('Taxe / Commission (%)', suffix: '%'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _commFixedCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(color: Colors.white),
                              decoration: _inputDec('Frais fixe / commande (€)', suffix: '€'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Frais bancaires Stripe (~1,5 % + 0,25 €)',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _stripeChip(StripeFeeModes.platform, 'OpenFood (100 %)'),
                        _stripeChip(StripeFeeModes.split50, 'Partagés 50/50'),
                        _stripeChip(StripeFeeModes.restaurant, 'Restaurant (100 %)'),
                      ],
                    ),
                    if (_feeShareMode != FeeShareModes.fullTotal) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _restaurantReceivesDeliveryFee,
                        activeThumbColor: AppTheme.emeraldGreen,
                        title: const Text(
                          'Reverser les frais de livraison au restaurant',
                          style: TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                        onChanged: (v) =>
                            setState(() => _restaurantReceivesDeliveryFee = v),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          const Text(
                            'Simul. 29,75 € (plats 25 €) :',
                            style: TextStyle(color: Colors.white60, fontSize: 12),
                          ),
                          Text(
                            'Restaurant : ${breakdown.restaurantTransferAmount.toStringAsFixed(2).replaceAll('.', ',')} €',
                            style: const TextStyle(
                              color: AppTheme.emeraldGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            'OpenFood net : ${breakdown.openFoodNetShare.toStringAsFixed(2).replaceAll('.', ',')} €',
                            style: const TextStyle(
                              color: Colors.lightBlueAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            'Livreur : ${breakdown.driverDeliveryShare.toStringAsFixed(2).replaceAll('.', ',')} €',
                            style: const TextStyle(
                              color: Colors.orangeAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const Divider(color: Colors.white12, height: 28),

                    // Mise en avant (ACTIF)
                    _sectionHeader(
                      Icons.trending_up_rounded,
                      'Mise en avant dans l\'application',
                      trailing: _statusTag('ACTIF', AppTheme.emeraldGreen),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _priorityCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec(
                              'Priorité de classement (0 – 100)',
                              helper: 'Plus le chiffre est élevé, plus le resto remonte',
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _featuredInApp,
                            activeThumbColor: AppTheme.emeraldGreen,
                            title: const Text(
                              'Mis en avant dans l\'app',
                              style: TextStyle(color: Colors.white, fontSize: 13.5),
                            ),
                            onChanged: (v) => setState(() => _featuredInApp = v),
                          ),
                        ),
                      ],
                    ),

                    const Divider(color: Colors.white12, height: 28),

                    // Communication (INDICATIF)
                    _sectionHeader(
                      Icons.campaign_outlined,
                      'Communication & Avantages',
                      trailing: _statusTag('INDICATIF', Colors.amberAccent),
                    ),
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.amberAccent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.amberAccent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Text(
                        'Ces éléments sont affichés à titre indicatif pour vous et le restaurateur (ils ne déclenchent pas de campagne automatique).',
                        style: TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _commLevelCtrl,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Niveau (ex: Essentielle, Renforcée)'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _postsCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Posts / mois'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _pushCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Push / mois'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _commDetailsCtrl,
                      maxLines: 2,
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDec('Détails de communication (indicatif)'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _newPerkCtrl,
                            onSubmitted: (_) => _addPerk(),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDec('Ajouter un avantage libre'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: _addPerk,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Ajouter'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.emeraldGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_customPerks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _customPerks
                            .asMap()
                            .entries
                            .map(
                              (e) => Chip(
                                label: Text(
                                  e.value,
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                ),
                                backgroundColor: Colors.white10,
                                deleteIconColor: Colors.redAccent,
                                onDeleted: () =>
                                    setState(() => _customPerks.removeAt(e.key)),
                              ),
                            )
                            .toList(),
                      ),
                    ],

                    if (_isEditing && widget.assignedRestaurantsCount > 0) ...[
                      const Divider(color: Colors.white12, height: 28),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _propagateToAssigned,
                        activeColor: AppTheme.emeraldGreen,
                        title: Text(
                          'Appliquer immédiatement aux ${widget.assignedRestaurantsCount} restaurant(s) déjà sur ce palier',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: const Text(
                          'Met à jour badge, commission, frais, abonnement, mise en avant et communication sans modifier leur date de fin d\'abonnement.',
                          style: TextStyle(color: Colors.white60, fontSize: 11.5),
                        ),
                        onChanged: (v) =>
                            setState(() => _propagateToAssigned = v ?? false),
                      ),
                    ],
                    if (_isDefault && widget.unassignedRestaurantsCount > 0) ...[
                      if (!(_isEditing && widget.assignedRestaurantsCount > 0))
                        const Divider(color: Colors.white12, height: 28),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _propagateToUnassignedDefault,
                        activeColor: AppTheme.emeraldGreen,
                        title: Text(
                          'Appliquer immédiatement aux ${widget.unassignedRestaurantsCount} restaurant(s) utilisant la formule par défaut (aucune formule sélectionnée)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: const Text(
                          'Conserve « aucune formule spécifique » afin qu\'ils continuent de suivre automatiquement les futures évolutions de la formule par défaut.',
                          style: TextStyle(color: Colors.white60, fontSize: 11.5),
                        ),
                        onChanged: (v) => setState(
                          () => _propagateToUnassignedDefault = v ?? false,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            // Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Annuler', style: TextStyle(color: Colors.white70)),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(_isEditing ? 'Enregistrer' : 'Créer le palier'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stripeChip(String value, String label) {
    final selected = _stripeFeeMode == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? AppTheme.emeraldGreen : Colors.white70,
        fontSize: 12,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(
        color: selected ? AppTheme.emeraldGreen : Colors.white24,
      ),
      onSelected: (_) => setState(() => _stripeFeeMode = value),
    );
  }
}
