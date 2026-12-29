import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../../../services/restaurant_admin_service.dart';
import '../../../../../services/restaurant_plans_service.dart';
import '../../../../../theme/app_theme.dart';
import '../../../../../widgets/glass_container.dart';
import '../../../../../widgets/ovh_image_upload_field.dart';
import '../../../../../widgets/restaurant_lifecycle_dialogs.dart';
import '../../../../../widgets/restaurant_plan_badge.dart';
import '../../../../../widgets/stripe_connect_onboarding_panel.dart';

class RestoInfoTab extends StatefulWidget {
  final RestaurantModel restaurant;
  const RestoInfoTab({super.key, required this.restaurant});

  @override
  State<RestoInfoTab> createState() => _RestoInfoTabState();
}

class _RestoInfoTabState extends State<RestoInfoTab> {
  late TextEditingController _nameCtrl;
  late TextEditingController _imgCtrl;
  late TextEditingController _typeCtrl;
  late TextEditingController _zoneCtrl;
  late TextEditingController _latCtrl;
  late TextEditingController _lngCtrl;
  late TextEditingController _fbCtrl;
  late TextEditingController _igCtrl;
  late TextEditingController _ttCtrl;
  late TextEditingController _stripeAccCtrl;
  late TextEditingController _startingPriceCtrl;
  late TextEditingController _commissionPercentCtrl;
  late TextEditingController _commissionFixedCtrl;
  late String _status;
  late String _feeShareMode;
  late String _stripeFeeMode;
  late bool _restaurantReceivesDeliveryFee;
  String? _selectedPlanId;
  String? _planName;
  String? _planBadgeLabel;
  String? _planBadgeColor;
  String? _planBadgeIcon;
  double _planSubscriptionPrice = 0.0;
  String _planBillingCycle = PlanBillingCycles.monthly;
  String _planDurationType = PlanDurationTypes.infinite;
  DateTime? _planStartedAt;
  DateTime? _planExpiresAt;
  int _planHighlightPriority = 0;
  bool _planFeaturedInApp = false;
  String _planCommunicationLevel = '';
  int _planCommunicationPosts = 0;
  int _planCommunicationPush = 0;
  String _planCommunicationDetails = '';
  List<String> _planCustomPerks = const [];
  late RestaurantFeeShareRule _fallbackRule;
  late Future<RestaurantSalesSummary> _salesSummaryFuture;
  bool _isLoading = false;

  final Map<String, DaySchedule> _schedule = {};

  String _normalizeStatus(RestaurantModel resto) {
    if (!resto.isVisibleToCustomers) return RestaurantModel.hiddenStatus;
    if (resto.status == 'inactif') return 'inactif';
    return 'actif';
  }

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.restaurant.name);
    _imgCtrl = TextEditingController(text: widget.restaurant.imageUrl);
    _typeCtrl = TextEditingController(text: widget.restaurant.type);
    _zoneCtrl = TextEditingController(text: widget.restaurant.zone);
    _latCtrl = TextEditingController(text: widget.restaurant.lat.toString());
    _lngCtrl = TextEditingController(text: widget.restaurant.lng.toString());
    _fbCtrl = TextEditingController(text: widget.restaurant.facebook);
    _igCtrl = TextEditingController(text: widget.restaurant.instagram);
    _ttCtrl = TextEditingController(text: widget.restaurant.tiktok);
    _stripeAccCtrl = TextEditingController(text: widget.restaurant.stripeAccountId);
    _startingPriceCtrl = TextEditingController(
      text: widget.restaurant.startingPrice != null
          ? (widget.restaurant.startingPrice! % 1 == 0
              ? widget.restaurant.startingPrice!.toInt().toString()
              : widget.restaurant.startingPrice!.toStringAsFixed(2))
          : '',
    );
    _status = _normalizeStatus(widget.restaurant);
    _commissionPercentCtrl = TextEditingController();
    _commissionFixedCtrl = TextEditingController();
    _initFeeShareFields();
    _salesSummaryFuture = RestaurantAdminService.inspectRestaurantForDeletion(widget.restaurant.id);

    _initOpeningHours();
  }

  void _initFeeShareFields() {
    final rule = widget.restaurant.feeShareRule;
    _feeShareMode = RestaurantFeeShareRule.normalizeMode(rule.feeShareMode);
    _stripeFeeMode = RestaurantFeeShareRule.normalizeStripeFeeMode(rule.stripeFeeMode);
    _restaurantReceivesDeliveryFee = rule.restaurantReceivesDeliveryFee;
    final pct = RestaurantFeeShareRule.sanitizePercent(rule.platformCommissionPercent);
    final fix = RestaurantFeeShareRule.sanitizeFixed(rule.platformCommissionFixed);
    _commissionPercentCtrl.text = pct == 0
        ? '0'
        : (pct % 1 == 0 ? pct.toInt().toString() : pct.toStringAsFixed(2));
    _commissionFixedCtrl.text = fix == 0 ? '0' : fix.toStringAsFixed(2);
    _initPlanFields();
  }

  void _initPlanFields() {
    final r = widget.restaurant;
    _selectedPlanId = r.planId;
    _planName = r.planName;
    _planBadgeLabel = r.planBadgeLabel;
    _planBadgeColor = r.planBadgeColor;
    _planBadgeIcon = r.planBadgeIcon;
    _planSubscriptionPrice = r.planSubscriptionPrice;
    _planBillingCycle = RestaurantPlanHelper.normalizeBillingCycle(r.planBillingCycle);
    _planDurationType = RestaurantPlanHelper.normalizeDurationType(r.planDurationType);
    _planStartedAt = r.planStartedAt;
    _planExpiresAt = r.planExpiresAt;
    _planHighlightPriority = r.planHighlightPriority;
    _planFeaturedInApp = r.planFeaturedInApp;
    _planCommunicationLevel = r.planCommunicationLevel;
    _planCommunicationPosts = r.planCommunicationPostsPerMonth;
    _planCommunicationPush = r.planCommunicationPushPerMonth;
    _planCommunicationDetails = r.planCommunicationDetails;
    _planCustomPerks = List<String>.from(r.planCustomPerks);
    _fallbackRule = r.fallbackFeeShareRule;
  }

  void _applySelectedPlan(
    RestaurantPlanModel? plan, {
    RestaurantPlanModel? defaultPlan,
  }) {
    setState(() {
      if (plan == null) {
        _selectedPlanId = null;
        _planDurationType = PlanDurationTypes.infinite;
        _planExpiresAt = null;
        if (defaultPlan != null) {
          _planName = defaultPlan.name;
          _planBadgeLabel = defaultPlan.displayBadgeLabel;
          _planBadgeColor = defaultPlan.badgeColorHex;
          _planBadgeIcon = defaultPlan.badgeIconKey;
          _planSubscriptionPrice = defaultPlan.monthlySubscriptionPrice;
          _planBillingCycle = defaultPlan.billingCycle;
          _planHighlightPriority = defaultPlan.highlightPriority;
          _planFeaturedInApp = defaultPlan.featuredInApp;
          _planCommunicationLevel = defaultPlan.communicationLevel;
          _planCommunicationPosts = defaultPlan.communicationPostsPerMonth;
          _planCommunicationPush = defaultPlan.communicationPushPerMonth;
          _planCommunicationDetails = defaultPlan.communicationDetails;
          _planCustomPerks = List<String>.from(defaultPlan.customPerks);
          _fallbackRule = defaultPlan.feeShareRule;

          _feeShareMode = RestaurantFeeShareRule.normalizeMode(defaultPlan.feeShareMode);
          final pct = RestaurantFeeShareRule.sanitizePercent(defaultPlan.platformCommissionPercent);
          final fix = RestaurantFeeShareRule.sanitizeFixed(defaultPlan.platformCommissionFixed);
          _commissionPercentCtrl.text = pct == 0
              ? '0'
              : (pct % 1 == 0 ? pct.toInt().toString() : pct.toStringAsFixed(2));
          _commissionFixedCtrl.text = fix == 0 ? '0' : fix.toStringAsFixed(2);
          _stripeFeeMode = RestaurantFeeShareRule.normalizeStripeFeeMode(defaultPlan.stripeFeeMode);
          _restaurantReceivesDeliveryFee = defaultPlan.restaurantReceivesDeliveryFee;
        } else {
          _planName = null;
          _planBadgeLabel = null;
          _planBadgeColor = null;
          _planBadgeIcon = null;
          _planSubscriptionPrice = 0.0;
          _planBillingCycle = PlanBillingCycles.monthly;
          _planHighlightPriority = 0;
          _planFeaturedInApp = false;
          _planCommunicationLevel = '';
          _planCommunicationPosts = 0;
          _planCommunicationPush = 0;
          _planCommunicationDetails = '';
          _planCustomPerks = const [];
        }
        return;
      }

      _selectedPlanId = plan.id;
      _planName = plan.name;
      _planBadgeLabel = plan.displayBadgeLabel;
      _planBadgeColor = plan.badgeColorHex;
      _planBadgeIcon = plan.badgeIconKey;
      _planSubscriptionPrice = plan.monthlySubscriptionPrice;
      _planBillingCycle = plan.billingCycle;
      _planStartedAt ??= DateTime.now();
      _planHighlightPriority = plan.highlightPriority;
      _planFeaturedInApp = plan.featuredInApp;
      _planCommunicationLevel = plan.communicationLevel;
      _planCommunicationPosts = plan.communicationPostsPerMonth;
      _planCommunicationPush = plan.communicationPushPerMonth;
      _planCommunicationDetails = plan.communicationDetails;
      _planCustomPerks = List<String>.from(plan.customPerks);
      if (defaultPlan != null) {
        _fallbackRule = defaultPlan.feeShareRule;
      }

      // Apply plan's active fee/commission rules to form fields
      _feeShareMode = RestaurantFeeShareRule.normalizeMode(plan.feeShareMode);
      final pct = RestaurantFeeShareRule.sanitizePercent(plan.platformCommissionPercent);
      final fix = RestaurantFeeShareRule.sanitizeFixed(plan.platformCommissionFixed);
      _commissionPercentCtrl.text = pct == 0
          ? '0'
          : (pct % 1 == 0 ? pct.toInt().toString() : pct.toStringAsFixed(2));
      _commissionFixedCtrl.text = fix == 0 ? '0' : fix.toStringAsFixed(2);
      _stripeFeeMode = RestaurantFeeShareRule.normalizeStripeFeeMode(plan.stripeFeeMode);
      _restaurantReceivesDeliveryFee = plan.restaurantReceivesDeliveryFee;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _imgCtrl.dispose();
    _typeCtrl.dispose();
    _zoneCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _fbCtrl.dispose();
    _igCtrl.dispose();
    _ttCtrl.dispose();
    _stripeAccCtrl.dispose();
    _startingPriceCtrl.dispose();
    _commissionPercentCtrl.dispose();
    _commissionFixedCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant RestoInfoTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurant.id != widget.restaurant.id) {
      _nameCtrl.text = widget.restaurant.name;
      _imgCtrl.text = widget.restaurant.imageUrl;
      _typeCtrl.text = widget.restaurant.type;
      _zoneCtrl.text = widget.restaurant.zone;
      _latCtrl.text = widget.restaurant.lat.toString();
      _lngCtrl.text = widget.restaurant.lng.toString();
      _fbCtrl.text = widget.restaurant.facebook;
      _igCtrl.text = widget.restaurant.instagram;
      _ttCtrl.text = widget.restaurant.tiktok;
      _stripeAccCtrl.text = widget.restaurant.stripeAccountId ?? '';
      _status = _normalizeStatus(widget.restaurant);
      _initFeeShareFields();
      _initOpeningHours();
      _salesSummaryFuture = RestaurantAdminService.inspectRestaurantForDeletion(widget.restaurant.id);
    } else if (!_isLoading &&
        (oldWidget.restaurant.status != widget.restaurant.status ||
            oldWidget.restaurant.isDisabled != widget.restaurant.isDisabled)) {
      _status = _normalizeStatus(widget.restaurant);
    } else if (!_isLoading && oldWidget.restaurant.openingHours != widget.restaurant.openingHours) {
      _initOpeningHours();
    }
  }

  void _initOpeningHours() {
    final raw = widget.restaurant.openingHours;
    final defaults = OpeningHoursHelper.defaultOpeningHours();
    for (final day in OpeningHoursHelper.dayKeys) {
      if (raw != null && raw[day] is Map && (raw[day] as Map).isNotEmpty) {
        _schedule[day] = DaySchedule.fromJson(Map<String, dynamic>.from(raw[day] as Map));
      } else if (defaults[day] is Map) {
        _schedule[day] = DaySchedule.fromJson(Map<String, dynamic>.from(defaults[day] as Map));
      } else {
        _schedule[day] = const DaySchedule(isOpen: false);
      }
    }
  }

  void _applyStandardHours() {
    setState(() {
      final defaults = OpeningHoursHelper.defaultOpeningHours();
      for (final day in OpeningHoursHelper.dayKeys) {
        if (defaults[day] != null) {
          _schedule[day] = DaySchedule.fromJson(defaults[day]);
        }
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Horaires par défaut appliqués'),
        backgroundColor: AppTheme.emeraldGreen,
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _copyMondayToWeekdays() {
    final monday = _schedule['monday'];
    if (monday == null) return;
    setState(() {
      for (final day in ['tuesday', 'wednesday', 'thursday', 'friday']) {
        _schedule[day] = monday.copyWith();
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Horaires du lundi dupliqués sur mardi à vendredi'),
        backgroundColor: AppTheme.emeraldGreen,
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _pickTime(BuildContext context, String currentVal, Function(String) onSelected) async {
    final parts = currentVal.replaceAll('h', ':').split(':');
    final initial = TimeOfDay(
      hour: parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 12) : 12,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.emeraldGreen,
              onPrimary: Colors.white,
              surface: Color(0xFF1E2620),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      final h = picked.hour.toString().padLeft(2, '0');
      final m = picked.minute.toString().padLeft(2, '0');
      setState(() {
        onSelected('$h:$m');
      });
    }
  }

  Future<void> _submitInfo() async {
    if (_nameCtrl.text.isEmpty) return;
    final stripeAccountId = _stripeAccCtrl.text.trim();
    if (stripeAccountId.isNotEmpty && !DriverPayoutHelper.isValidStripeAccountId(stripeAccountId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ID Compte Stripe invalide : il doit commencer par acct_ (ex: acct_1Nxxxx)'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final rawPct = _commissionPercentCtrl.text.trim().replaceAll(',', '.');
    final double? commissionPercent = rawPct.isEmpty ? 0.0 : double.tryParse(rawPct);
    if (commissionPercent == null || commissionPercent < 0 || commissionPercent > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Commission (%) invalide : entrez un nombre entre 0 et 100.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final rawFix = _commissionFixedCtrl.text.trim().replaceAll(',', '.');
    final double? commissionFixed = rawFix.isEmpty ? 0.0 : double.tryParse(rawFix);
    if (commissionFixed == null || commissionFixed < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Commission fixe (€) invalide : entrez un montant >= 0.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final Map<String, dynamic> openingHoursMap = {};
      _schedule.forEach((day, schedule) {
        openingHoursMap[day] = schedule.toJson();
      });

      final double? startingPrice = _startingPriceCtrl.text.trim().isNotEmpty
          ? double.tryParse(_startingPriceCtrl.text.trim().replaceAll(',', '.'))
          : null;

      final effectivePlanExpiry = _planDurationType == PlanDurationTypes.untilDate
          ? (_planExpiresAt != null
              ? DateTime(_planExpiresAt!.year, _planExpiresAt!.month, _planExpiresAt!.day, 23, 59, 59)
              : null)
          : null;

      final dataToUpdate = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'imageUrl': _imgCtrl.text.trim(),
        'type': _typeCtrl.text.trim(),
        'zone': _zoneCtrl.text.trim(),
        'lat': double.tryParse(_latCtrl.text) ?? widget.restaurant.lat,
        'lng': double.tryParse(_lngCtrl.text) ?? widget.restaurant.lng,
        'facebook': _fbCtrl.text.trim(),
        'instagram': _igCtrl.text.trim(),
        'tiktok': _ttCtrl.text.trim(),
        'stripeAccountId': stripeAccountId.isNotEmpty ? stripeAccountId : null,
        'feeShareMode': RestaurantFeeShareRule.normalizeMode(_feeShareMode),
        'platformCommissionPercent': RestaurantFeeShareRule.sanitizePercent(commissionPercent),
        'platformCommissionFixed': RestaurantFeeShareHelper.roundCurrency(commissionFixed),
        'stripeFeeMode': RestaurantFeeShareRule.normalizeStripeFeeMode(_stripeFeeMode),
        'restaurantReceivesDeliveryFee': _restaurantReceivesDeliveryFee,
        'planId': _selectedPlanId,
        'planName': _planName,
        'planBadgeLabel': _planBadgeLabel,
        'planBadgeColor': _planBadgeColor,
        'planBadgeIcon': _planBadgeIcon,
        'planSubscriptionPrice': _planSubscriptionPrice,
        'planBillingCycle': _planBillingCycle,
        'planDurationType': _planDurationType,
        'planStartedAt': _planStartedAt != null ? Timestamp.fromDate(_planStartedAt!) : null,
        'planExpiresAt': effectivePlanExpiry != null ? Timestamp.fromDate(effectivePlanExpiry) : null,
        'planHighlightPriority': _planHighlightPriority.clamp(0, 100),
        'planFeaturedInApp': _planFeaturedInApp,
        'planCommunicationLevel': _planCommunicationLevel,
        'planCommunicationPostsPerMonth': _planCommunicationPosts,
        'planCommunicationPushPerMonth': _planCommunicationPush,
        'planCommunicationDetails': _planCommunicationDetails,
        'planCustomPerks': _planCustomPerks,
        'planFallbackFeeShareMode': RestaurantFeeShareRule.normalizeMode(_fallbackRule.feeShareMode),
        'planFallbackCommissionPercent': RestaurantFeeShareRule.sanitizePercent(_fallbackRule.platformCommissionPercent),
        'planFallbackCommissionFixed': RestaurantFeeShareRule.sanitizeFixed(_fallbackRule.platformCommissionFixed),
        'planFallbackStripeFeeMode': RestaurantFeeShareRule.normalizeStripeFeeMode(_fallbackRule.stripeFeeMode),
        'planFallbackReceivesDeliveryFee': _fallbackRule.restaurantReceivesDeliveryFee,
        'status': _status,
        'isDisabled': RestaurantModel.isHiddenStatus(_status),
        'openingHours': openingHoursMap,
        'startingPrice': startingPrice,
      };

      await FirebaseFirestore.instance
          .collection('restaurants')
          .doc(widget.restaurant.id)
          .set(dataToUpdate, SetOptions(merge: true));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Informations et horaires enregistrés avec succès !', style: TextStyle(color: Colors.white)),
            backgroundColor: AppTheme.emeraldGreen,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    String? helperText,
    String? suffixText,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: TextField(
        controller: ctrl,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          helperText: helperText,
          helperStyle: const TextStyle(color: Colors.white54, fontSize: 11),
          suffixText: suffixText,
          suffixStyle: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold),
          labelStyle: const TextStyle(color: Colors.white54),
          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
        ),
      ),
    );
  }

  RestaurantFeeShareRule _currentRulePreview() {
    final pct = double.tryParse(_commissionPercentCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final fix = double.tryParse(_commissionFixedCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    return RestaurantFeeShareRule(
      feeShareMode: _feeShareMode,
      platformCommissionPercent: RestaurantFeeShareRule.sanitizePercent(pct),
      platformCommissionFixed: RestaurantFeeShareRule.sanitizeFixed(fix),
      stripeFeeMode: _stripeFeeMode,
      restaurantReceivesDeliveryFee: _restaurantReceivesDeliveryFee,
    );
  }

  void _applyDefaultOpenFoodRule() {
    setState(() {
      _feeShareMode = FeeShareModes.commission;
      _commissionPercentCtrl.text = '22';
      _commissionFixedCtrl.text = '0';
      _stripeFeeMode = StripeFeeModes.platform;
      _restaurantReceivesDeliveryFee = false;
    });
  }

  String _formatEuro(double value) => '${value.toStringAsFixed(2).replaceAll('.', ',')} €';

  Future<void> _pickPlanExpiryDate() async {
    final now = DateTime.now();
    final initial = _planExpiresAt != null && _planExpiresAt!.isAfter(now)
        ? _planExpiresAt!
        : now.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.emeraldGreen,
              onPrimary: Colors.white,
              surface: Color(0xFF1E2620),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _planDurationType = PlanDurationTypes.untilDate;
        _planExpiresAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      });
    }
  }

  void _addMonthsToExpiry(int months) {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + months, now.day, 23, 59, 59);
    setState(() {
      _planDurationType = PlanDurationTypes.untilDate;
      _planExpiresAt = next;
    });
  }

  Widget _buildPlanSelectionSection(bool isMobile) {
    final bool isExpired = RestaurantPlanHelper.isExpired(
      durationType: _planDurationType,
      expiresAt: _planExpiresAt,
    );
    final bool isExpiringSoon = !isExpired &&
        ((RestaurantPlanHelper.daysRemaining(
                  durationType: _planDurationType,
                  expiresAt: _planExpiresAt,
                ) ??
                999) <=
            7);

    return StreamBuilder<List<RestaurantPlanModel>>(
      stream: RestaurantPlansService.watchPlans(),
      builder: (context, snap) {
        final plans = snap.data ?? const <RestaurantPlanModel>[];
        final defaultPlan = RestaurantPlanHelper.resolveDefaultPlan(plans);
        final currentInList = _selectedPlanId != null &&
            plans.any((p) => p.id == _selectedPlanId);
        final String dropdownValue = currentInList ? _selectedPlanId! : '__none__';
        final bool usingDefault = dropdownValue == '__none__' && defaultPlan != null;
        final String previewLabel = usingDefault
            ? defaultPlan.displayBadgeLabel
            : (_planBadgeLabel?.trim().isNotEmpty == true
                ? _planBadgeLabel!.trim()
                : (_planName?.trim().isNotEmpty == true ? _planName!.trim() : 'Standard'));
        final String previewColor = usingDefault
            ? defaultPlan.badgeColorHex
            : (_planBadgeColor ?? PlanBadgeColors.slate);
        final String previewIcon = usingDefault
            ? defaultPlan.badgeIconKey
            : (_planBadgeIcon ?? PlanBadgeIcons.store);
        final String previewSubtitle = usingDefault
            ? 'Formule par défaut'
            : RestaurantPlanHelper.formatValidityFr(
                durationType: _planDurationType,
                expiresAt: _planExpiresAt,
              );

        return Container(
          width: double.infinity,
          padding: EdgeInsets.all(isMobile ? 14 : 18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (isExpired
                      ? Colors.redAccent
                      : planBadgeColor(previewColor))
                  .withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.workspace_premium_rounded, color: AppTheme.emeraldGreen, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Palier / Formule du restaurant',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  RestaurantPlanBadge(
                    label: previewLabel,
                    colorHex: previewColor,
                    iconKey: previewIcon,
                    isExpired: isExpired,
                    isExpiringSoon: isExpiringSoon,
                    subtitle: previewSubtitle,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('plan_$dropdownValue'),
                initialValue: dropdownValue,
                isExpanded: true,
                dropdownColor: AppTheme.darkBackground,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: const InputDecoration(
                  labelText: 'Formule attribuée',
                  helperText: 'Choisir un palier pré-remplit commission, frais, abonnement, mise en avant et communication.',
                  helperStyle: TextStyle(color: Colors.white54, fontSize: 11),
                  labelStyle: TextStyle(color: Colors.white54),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
                items: [
                  DropdownMenuItem(
                    value: '__none__',
                    child: Text(
                      defaultPlan != null
                          ? 'Par défaut — ${defaultPlan.name} (${defaultPlan.formatSubscriptionLabelFr()} • ${defaultPlan.feeShareMode == FeeShareModes.commission ? "${defaultPlan.platformCommissionPercent % 1 == 0 ? defaultPlan.platformCommissionPercent.toInt() : defaultPlan.platformCommissionPercent.toStringAsFixed(1)} %" : "0 %"} comm.)'
                          : 'Par défaut (Barème standard)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...plans.map(
                    (p) => DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        '${p.name} — ${p.formatSubscriptionLabelFr()} • ${p.feeShareMode == FeeShareModes.commission ? "${p.platformCommissionPercent % 1 == 0 ? p.platformCommissionPercent.toInt() : p.platformCommissionPercent.toStringAsFixed(1)} %" : "0 %"} comm.${p.featuredInApp ? " • ★ Mis en avant" : ""}${p.isDefault ? " • (Défaut)" : ""}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  if (val == '__none__') {
                    _applySelectedPlan(null, defaultPlan: defaultPlan);
                  } else {
                    final matched = plans.where((p) => p.id == val).firstOrNull;
                    _applySelectedPlan(matched, defaultPlan: defaultPlan);
                  }
                },
              ),
              if (plans.isEmpty) ...[
                const SizedBox(height: 8),
                const Text(
                  'Aucun palier configuré. Rendez-vous dans l\'onglet « Formules & Paliers » pour créer vos offres.',
                  style: TextStyle(color: Colors.amberAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'Durée de validité de la formule',
                style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.all_inclusive, size: 15, color: AppTheme.emeraldGreen),
                    label: const Text('Durée infinie'),
                    selected: _planDurationType == PlanDurationTypes.infinite,
                    selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
                    backgroundColor: Colors.white10,
                    labelStyle: TextStyle(
                      color: _planDurationType == PlanDurationTypes.infinite ? AppTheme.emeraldGreen : Colors.white70,
                      fontWeight: _planDurationType == PlanDurationTypes.infinite ? FontWeight.bold : FontWeight.normal,
                    ),
                    side: BorderSide(
                      color: _planDurationType == PlanDurationTypes.infinite ? AppTheme.emeraldGreen : Colors.white24,
                    ),
                    onSelected: (_) => setState(() {
                      _planDurationType = PlanDurationTypes.infinite;
                      _planExpiresAt = null;
                    }),
                  ),
                  ChoiceChip(
                    avatar: Icon(
                      Icons.event_outlined,
                      size: 15,
                      color: isExpired ? Colors.redAccent : Colors.amberAccent,
                    ),
                    label: Text(
                      _planDurationType == PlanDurationTypes.untilDate && _planExpiresAt != null
                          ? 'Jusqu\'au ${RestaurantPlanHelper.formatDateFr(_planExpiresAt!)}'
                          : 'Limité jusqu\'à une date',
                    ),
                    selected: _planDurationType == PlanDurationTypes.untilDate,
                    selectedColor: (isExpired ? Colors.redAccent : Colors.amberAccent).withValues(alpha: 0.2),
                    backgroundColor: Colors.white10,
                    labelStyle: TextStyle(
                      color: _planDurationType == PlanDurationTypes.untilDate
                          ? (isExpired ? Colors.redAccent : Colors.amberAccent)
                          : Colors.white70,
                      fontWeight: _planDurationType == PlanDurationTypes.untilDate ? FontWeight.bold : FontWeight.normal,
                    ),
                    side: BorderSide(
                      color: _planDurationType == PlanDurationTypes.untilDate
                          ? (isExpired ? Colors.redAccent : Colors.amberAccent)
                          : Colors.white24,
                    ),
                    onSelected: (_) => _pickPlanExpiryDate(),
                  ),
                ],
              ),
              if (_planDurationType == PlanDurationTypes.untilDate) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ActionChip(
                      label: const Text('Choisir date', style: TextStyle(color: Colors.white, fontSize: 12)),
                      backgroundColor: Colors.white12,
                      avatar: const Icon(Icons.calendar_today, size: 14, color: AppTheme.emeraldGreen),
                      onPressed: _pickPlanExpiryDate,
                    ),
                    ActionChip(
                      label: const Text('+1 mois', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      backgroundColor: Colors.white10,
                      onPressed: () => _addMonthsToExpiry(1),
                    ),
                    ActionChip(
                      label: const Text('+3 mois', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      backgroundColor: Colors.white10,
                      onPressed: () => _addMonthsToExpiry(3),
                    ),
                    ActionChip(
                      label: const Text('+6 mois', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      backgroundColor: Colors.white10,
                      onPressed: () => _addMonthsToExpiry(6),
                    ),
                    ActionChip(
                      label: const Text('+1 an', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      backgroundColor: Colors.white10,
                      onPressed: () => _addMonthsToExpiry(12),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  isExpired
                      ? '⚠ Formule expirée : le barème de repli (${_fallbackRule.platformCommissionPercent % 1 == 0 ? _fallbackRule.platformCommissionPercent.toInt() : _fallbackRule.platformCommissionPercent.toStringAsFixed(1)} % comm.) s\'applique automatiquement côté Stripe et portails.'
                      : 'À expiration, le barème de repli (${_fallbackRule.platformCommissionPercent % 1 == 0 ? _fallbackRule.platformCommissionPercent.toInt() : _fallbackRule.platformCommissionPercent.toStringAsFixed(1)} % comm.) prendra automatiquement le relais et la mise en avant sera désactivée.',
                  style: TextStyle(
                    color: isExpired ? Colors.redAccent : Colors.white60,
                    fontSize: 11.5,
                  ),
                ),
              ],
              if (_selectedPlanId != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      Text(
                        'Abonnement : ${RestaurantPlanHelper.formatPriceLabelFr(_planSubscriptionPrice, _planBillingCycle)}',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Priorité app : $_planHighlightPriority/100${_planFeaturedInApp ? ' (★ Mis en avant)' : ''}',
                        style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Comm. (indicatif) : ${_planCommunicationLevel.isNotEmpty ? _planCommunicationLevel : '—'} • $_planCommunicationPosts post(s) / $_planCommunicationPush push',
                        style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFeeSharingRuleSection(bool isMobile) {
    final preview = RestaurantFeeShareHelper.calculateBreakdown(
      totalAmount: 29.75,
      foodAmount: 25.00,
      deliveryFee: 3.50,
      rule: _currentRulePreview(),
    );

    Widget stripeFeeChip(String value, String label) {
      final selected = _stripeFeeMode == value;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
        backgroundColor: Colors.white10,
        labelStyle: TextStyle(
          color: selected ? AppTheme.emeraldGreen : Colors.white70,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12.5,
        ),
        side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white24),
        onSelected: (_) => setState(() => _stripeFeeMode = value),
      );
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isMobile ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.account_balance_wallet_outlined, color: AppTheme.emeraldGreen, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Règle de partage des frais (Admin uniquement)',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Barème standard : Panier 22 % OpenFood / 78 % Restaurateur • Service 100 % OpenFood • Livraison 100 % Livreur',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: _applyDefaultOpenFoodRule,
                icon: const Icon(Icons.restore, size: 16, color: AppTheme.emeraldGreen),
                label: const Text('Barème standard (22 % / 78 %)', style: TextStyle(fontSize: 12, color: Colors.white)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppTheme.emeraldGreen.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _feeShareMode,
            isExpanded: true,
            dropdownColor: AppTheme.darkBackground,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: const InputDecoration(
              labelText: 'Mode de partage',
              labelStyle: TextStyle(color: Colors.white54),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
            ),
            items: const [
              DropdownMenuItem(
                value: FeeShareModes.commission,
                child: Text('Commission OpenFood sur panier sans frais (standard : 22 % / 78 %)', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: FeeShareModes.foodOnly,
                child: Text('100 % du panier sans frais au restaurant (0 % commission)', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: FeeShareModes.fullTotal,
                child: Text('100 % du total commande reversé au restaurant', overflow: TextOverflow.ellipsis),
              ),
            ],
            onChanged: (val) {
              if (val != null) {
                setState(() => _feeShareMode = val);
              }
            },
          ),
          if (_feeShareMode == FeeShareModes.commission) ...[
            const SizedBox(height: 16),
            if (isMobile) ...[
              _buildField(
                'Commission OpenFood (%)',
                _commissionPercentCtrl,
                suffixText: '%',
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              _buildField(
                'Commission fixe (€ / commande)',
                _commissionFixedCtrl,
                suffixText: '€',
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: _buildField(
                      'Commission OpenFood (%)',
                      _commissionPercentCtrl,
                      suffixText: '%',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildField(
                      'Commission fixe (€ / commande)',
                      _commissionFixedCtrl,
                      suffixText: '€',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
          ] else
            const SizedBox(height: 16),
          const Text(
            'Frais bancaires Stripe (~1,5 % + 0,25 €)',
            style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              stripeFeeChip(StripeFeeModes.platform, 'OpenFood (100 %)'),
              stripeFeeChip(StripeFeeModes.split50, 'Partagés 50/50'),
              stripeFeeChip(StripeFeeModes.restaurant, 'Restaurant (100 %)'),
            ],
          ),
          if (_feeShareMode != FeeShareModes.fullTotal) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Switch(
                  value: _restaurantReceivesDeliveryFee,
                  activeThumbColor: AppTheme.emeraldGreen,
                  activeTrackColor: AppTheme.emeraldGreen.withValues(alpha: 0.5),
                  onChanged: (val) => setState(() => _restaurantReceivesDeliveryFee = val),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reverser aussi les frais de livraison au restaurant',
                        style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Utile si le restaurant assure sa propre livraison',
                        style: TextStyle(color: Colors.white54, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Aperçu en direct • Simulation (Plats 25,00 € + Service 1,25 € + Livraison 3,50 € = 29,75 €)',
                  style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Part Restaurant : ${_formatEuro(preview.restaurantTransferAmount)}',
                      style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    Text(
                      'Part OpenFood (net) : ${_formatEuro(preview.openFoodNetShare)}',
                      style: const TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    Text(
                      'Part Livreur (livraison) : ${_formatEuro(preview.driverDeliveryShare)}',
                      style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    if (preview.commissionAmount > 0)
                      Text(
                        'Commission plats : ${_formatEuro(preview.commissionAmount)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                    if (_feeShareMode != FeeShareModes.fullTotal && preview.serviceFees > 0)
                      Text(
                        'Frais service (OpenFood) : ${_formatEuro(preview.serviceFees)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                    if (preview.restaurantStripeFee > 0)
                      Text(
                        'Frais Stripe déduits : ${_formatEuro(preview.restaurantStripeFee)}',
                        style: const TextStyle(color: Colors.amberAccent, fontSize: 12.5),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Transfert Stripe restaurant : ${_formatEuro(preview.restaurantTransferAmount)} • Encaissé OpenFood avant virement livreur : ${_formatEuro(preview.platformShareAmount)}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeChip(String time, VoidCallback onTap) {
    final display = OpeningHoursHelper.formatTimeDisplay(time);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.access_time, size: 14, color: AppTheme.emeraldGreen),
            const SizedBox(width: 6),
            Text(
              display.isEmpty ? 'Choisir' : display,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLifecycleAdminSection() {
    final bool isHidden = !widget.restaurant.isVisibleToCustomers;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: (isHidden ? Colors.orangeAccent : Colors.redAccent).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isHidden ? Colors.orangeAccent : Colors.redAccent).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isHidden ? Icons.visibility_off : Icons.admin_panel_settings_outlined,
                color: isHidden ? Colors.orangeAccent : Colors.redAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Visibilité client & Suppression',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              IconButton(
                tooltip: 'Actualiser le compteur de ventes',
                onPressed: () {
                  setState(() {
                    _salesSummaryFuture =
                        RestaurantAdminService.inspectRestaurantForDeletion(widget.restaurant.id);
                  });
                },
                icon: const Icon(Icons.refresh, color: Colors.white60, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isHidden
                ? 'Ce restaurant est actuellement désactivé et masqué aux clients.'
                : 'Désactivez ce restaurant pour le cacher aux clients tout en conservant l’historique, ou supprimez-le s’il n’a fait aucune vente.',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          FutureBuilder<RestaurantSalesSummary>(
            future: _salesSummaryFuture,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen),
                  ),
                );
              }
              final summary = snap.data;
              if (summary == null) {
                return const SizedBox.shrink();
              }
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (summary.canDelete ? AppTheme.emeraldGreen : Colors.orangeAccent)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (summary.canDelete ? AppTheme.emeraldGreen : Colors.orangeAccent)
                            .withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      summary.canDelete
                          ? '0 vente enregistrée • Suppression autorisée'
                          : '${summary.salesCount} vente(s) • Suppression bloquée',
                      style: TextStyle(
                        color: summary.canDelete ? AppTheme.emeraldGreen : Colors.orangeAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final changed = await RestaurantLifecycleDialogs.confirmAndToggleDisabled(
                        context,
                        widget.restaurant,
                      );
                      if (changed && mounted) {
                        setState(() {
                          _status = !widget.restaurant.isVisibleToCustomers
                              ? 'actif'
                              : RestaurantModel.hiddenStatus;
                        });
                      }
                    },
                    icon: Icon(
                      isHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      size: 17,
                    ),
                    label: Text(isHidden ? 'Réactiver le restaurant' : 'Désactiver (cacher aux clients)'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isHidden ? AppTheme.emeraldGreen : Colors.orangeAccent,
                      side: BorderSide(
                        color: (isHidden ? AppTheme.emeraldGreen : Colors.orangeAccent)
                            .withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final deleted = await RestaurantLifecycleDialogs.confirmAndDeleteRestaurant(
                        context,
                        widget.restaurant,
                      );
                      if (deleted && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: Text(
                      summary.canDelete ? 'Supprimer définitivement' : 'Supprimer (0 vente requis)',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: summary.canDelete ? Colors.redAccent : Colors.white12,
                      foregroundColor: summary.canDelete ? Colors.white : Colors.white54,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildOpeningHoursSection(bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(Icons.schedule, color: AppTheme.emeraldGreen, size: 22),
            const SizedBox(width: 8),
            const Text(
              'Horaires & Jours d\'ouverture',
              style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const Spacer(),
            ElevatedButton.icon(
              onPressed: _isLoading ? null : _submitInfo,
              icon: _isLoading
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save, size: 16),
              label: const Text('Enregistrer les horaires'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emeraldGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Définissez les créneaux d\'ouverture pour chaque jour. L\'application mobile affichera automatiquement si le restaurant est ouvert ou fermé.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _applyStandardHours,
              icon: const Icon(Icons.restore, size: 16, color: AppTheme.emeraldGreen),
              label: const Text('Horaires types (11h30-14h30 / 18h30-22h30)', style: TextStyle(fontSize: 12, color: Colors.white)),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppTheme.emeraldGreen.withValues(alpha: 0.5)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _copyMondayToWeekdays,
              icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
              label: const Text('Dupliquer Lundi sur Mar–Ven', style: TextStyle(fontSize: 12, color: Colors.white)),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...OpeningHoursHelper.dayKeys.map((dayKey) {
          final schedule = _schedule[dayKey] ?? const DaySchedule(isOpen: false);
          final dayName = OpeningHoursHelper.dayNamesFr[dayKey] ?? dayKey;

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: schedule.isOpen ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: schedule.isOpen ? AppTheme.emeraldGreen.withValues(alpha: 0.25) : Colors.white10,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        dayName,
                        style: TextStyle(
                          color: schedule.isOpen ? Colors.white : Colors.white38,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      value: schedule.isOpen,
                      activeThumbColor: AppTheme.emeraldGreen,
                      activeTrackColor: AppTheme.emeraldGreen.withValues(alpha: 0.5),
                      onChanged: (val) {
                        setState(() {
                          final current = _schedule[dayKey] ?? schedule;
                          _schedule[dayKey] = current.copyWith(isOpen: val);
                        });
                      },
                    ),
                    Text(
                      schedule.isOpen ? 'Ouvert' : 'Fermé',
                      style: TextStyle(
                        color: schedule.isOpen ? AppTheme.emeraldGreen : Colors.white38,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (schedule.isOpen) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const Text('Service 1 :', style: TextStyle(color: Colors.white70, fontSize: 13)),
                      _buildTimeChip(schedule.open, () {
                        _pickTime(context, _schedule[dayKey]?.open ?? schedule.open, (newVal) {
                          final current = _schedule[dayKey] ?? schedule;
                          _schedule[dayKey] = current.copyWith(open: newVal);
                        });
                      }),
                      const Text('à', style: TextStyle(color: Colors.white54, fontSize: 13)),
                      _buildTimeChip(schedule.close, () {
                        _pickTime(context, _schedule[dayKey]?.close ?? schedule.close, (newVal) {
                          final current = _schedule[dayKey] ?? schedule;
                          _schedule[dayKey] = current.copyWith(close: newVal);
                        });
                      }),
                      const SizedBox(width: 12),
                      InkWell(
                        onTap: () {
                          setState(() {
                            final current = _schedule[dayKey] ?? schedule;
                            _schedule[dayKey] = current.copyWith(hasSecondSlot: !current.hasSecondSlot);
                          });
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: schedule.hasSecondSlot,
                              activeColor: AppTheme.emeraldGreen,
                              onChanged: (val) {
                                setState(() {
                                  final current = _schedule[dayKey] ?? schedule;
                                  _schedule[dayKey] = current.copyWith(hasSecondSlot: val ?? false);
                                });
                              },
                            ),
                            const Text('2ème service (soir)', style: TextStyle(color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ),
                      if (schedule.hasSecondSlot) ...[
                        _buildTimeChip(schedule.open2, () {
                          _pickTime(context, _schedule[dayKey]?.open2 ?? schedule.open2, (newVal) {
                            final current = _schedule[dayKey] ?? schedule;
                            _schedule[dayKey] = current.copyWith(open2: newVal);
                          });
                        }),
                        const Text('à', style: TextStyle(color: Colors.white54, fontSize: 13)),
                        _buildTimeChip(schedule.close2, () {
                          _pickTime(context, _schedule[dayKey]?.close2 ?? schedule.close2, (newVal) {
                            final current = _schedule[dayKey] ?? schedule;
                            _schedule[dayKey] = current.copyWith(close2: newVal);
                          });
                        }),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;
        final padding = isMobile ? 14.0 : 24.0;
        final innerPadding = isMobile ? 16.0 : 28.0;

        return SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: GlassContainer(
            padding: EdgeInsets.all(innerPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Informations Générales',
                  style: TextStyle(fontSize: isMobile ? 20 : 24, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 20),
                _buildField('Nom', _nameCtrl),
                const SizedBox(height: 12),
                OvhImageUploadField(
                  label: 'Photo de Couverture du Restaurant (Serveur OVH)',
                  controller: _imgCtrl,
                  folder: 'restaurants',
                ),
                const SizedBox(height: 16),
                if (isMobile) ...[
                  _buildField('Type (ex: Fusion)', _typeCtrl),
                  _buildField('Zone', _zoneCtrl),
                  _buildField(
                    'Montant minimum des plats (€)',
                    _startingPriceCtrl,
                    helperText: 'Affiché dans l\'application ("À partir de X €")',
                    suffixText: '€',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  _buildField('Latitude', _latCtrl),
                  _buildField('Longitude', _lngCtrl),
                ] else ...[
                  Row(
                    children: [
                      Expanded(child: _buildField('Type (ex: Fusion)', _typeCtrl)),
                      const SizedBox(width: 16),
                      Expanded(child: _buildField('Zone', _zoneCtrl)),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildField(
                          'Montant minimum des plats (€)',
                          _startingPriceCtrl,
                          helperText: 'Affiché dans l\'application ("À partir de X €")',
                          suffixText: '€',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: _buildField('Latitude', _latCtrl)),
                      const SizedBox(width: 16),
                      Expanded(child: _buildField('Longitude', _lngCtrl)),
                    ],
                  ),
                ],
                const Divider(color: Colors.white24, height: 36),
                const Text('Réseaux Sociaux', style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 17)),
                const SizedBox(height: 14),
                if (isMobile) ...[
                  _buildField('Facebook URL', _fbCtrl),
                  _buildField('Instagram URL', _igCtrl),
                  _buildField('TikTok URL', _ttCtrl),
                ] else ...[
                  Row(
                    children: [
                      Expanded(child: _buildField('Facebook URL', _fbCtrl)),
                      const SizedBox(width: 14),
                      Expanded(child: _buildField('Instagram URL', _igCtrl)),
                      const SizedBox(width: 14),
                      Expanded(child: _buildField('TikTok URL', _ttCtrl)),
                    ],
                  ),
                ],
                const Divider(color: Colors.white24, height: 36),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _stripeAccCtrl,
                  builder: (context, value, _) {
                    final raw = value.text.trim();
                    final isValid = DriverPayoutHelper.isValidStripeAccountId(raw);
                    final Color badgeColor;
                    final String badgeText;
                    if (raw.isEmpty) {
                      badgeColor = Colors.orangeAccent;
                      badgeText = 'Non configuré';
                    } else if (isValid) {
                      badgeColor = AppTheme.emeraldGreen;
                      badgeText = 'Stripe Connect actif';
                    } else {
                      badgeColor = Colors.redAccent;
                      badgeText = 'Format acct_... invalide';
                    }
                    return Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Paiements & Stripe', style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 17)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: badgeColor.withValues(alpha: 0.6)),
                          ),
                          child: Text(badgeText, style: TextStyle(color: badgeColor, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                _buildField(
                  'ID Compte Stripe Connect (ex: acct_123...)',
                  _stripeAccCtrl,
                  helperText: 'Réservé à l\'Admin. Les virements directs de ce restaurant utilisent cet ID.',
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _stripeAccCtrl,
                  builder: (context, value, _) {
                    return StripeConnectOnboardingPanel(
                      entityType: 'restaurant',
                      entityId: widget.restaurant.id,
                      partnerName: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : widget.restaurant.name,
                      currentStripeAccountId: value.text.trim(),
                      onAccountLinked: (accountId) {
                        setState(() => _stripeAccCtrl.text = accountId);
                      },
                    );
                  },
                ),
                const SizedBox(height: 16),
                _buildPlanSelectionSection(isMobile),
                const SizedBox(height: 16),
                _buildFeeSharingRuleSection(isMobile),
                const Divider(color: Colors.white24, height: 36),
                _buildOpeningHoursSection(isMobile),
                const Divider(color: Colors.white24, height: 36),
                if (isMobile) ...[
                  Row(
                    children: [
                      const Text('Statut : ', style: TextStyle(color: Colors.white70, fontSize: 15)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButton<String>(
                          value: _status,
                          isExpanded: true,
                          dropdownColor: AppTheme.darkBackground,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          items: const [
                            DropdownMenuItem(value: 'actif', child: Text('Ouvert / Actif (visible clients)', style: TextStyle(color: AppTheme.emeraldGreen))),
                            DropdownMenuItem(value: 'inactif', child: Text('Fermé temporairement (visible)', style: TextStyle(color: Colors.orangeAccent))),
                            DropdownMenuItem(value: RestaurantModel.hiddenStatus, child: Text('Désactivé (caché des clients)', style: TextStyle(color: Colors.redAccent))),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _status = val);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isLoading ? null : _submitInfo,
                      icon: _isLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
                      label: const Text('Enregistrer les modifications'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.emeraldGreen,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      const Text('Statut du restaurant: ', style: TextStyle(color: Colors.white70, fontSize: 16)),
                      const SizedBox(width: 16),
                      DropdownButton<String>(
                        value: _status,
                        dropdownColor: AppTheme.darkBackground,
                        style: const TextStyle(color: Colors.white, fontSize: 15),
                        items: const [
                          DropdownMenuItem(value: 'actif', child: Text('Ouvert / Actif (visible clients)', style: TextStyle(color: AppTheme.emeraldGreen))),
                          DropdownMenuItem(value: 'inactif', child: Text('Fermé temporairement (visible)', style: TextStyle(color: Colors.orangeAccent))),
                          DropdownMenuItem(value: RestaurantModel.hiddenStatus, child: Text('Désactivé (caché des clients)', style: TextStyle(color: Colors.redAccent))),
                        ],
                        onChanged: (val) {
                          if (val != null) setState(() => _status = val);
                        },
                      ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: _isLoading ? null : _submitInfo,
                        icon: _isLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
                        label: const Text('Enregistrer les modifications'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                        ),
                      ),
                    ],
                  ),
                ],
                const Divider(color: Colors.white24, height: 36),
                _buildLifecycleAdminSection(),
              ],
            ),
          ),
        );
      },
    );
  }
}
