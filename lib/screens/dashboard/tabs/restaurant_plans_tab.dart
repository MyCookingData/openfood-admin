import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/restaurant_plans_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';
import '../../../widgets/restaurant_plan_badge.dart';
import 'plan_editor_dialog.dart';

class RestaurantPlansTab extends StatefulWidget {
  const RestaurantPlansTab({super.key});

  @override
  State<RestaurantPlansTab> createState() => _RestaurantPlansTabState();
}

class _RestaurantPlansTabState extends State<RestaurantPlansTab> {
  bool _seeding = false;

  Future<void> _seedDefaults() async {
    setState(() => _seeding = true);
    try {
      await RestaurantPlansService.seedDefaultPlans();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppTheme.emeraldGreen,
            content: Text('3 paliers types créés : Standard, Pro et Premium.'),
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
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _setAsDefault(
    RestaurantPlanModel plan,
    int unassignedCount,
  ) async {
    if (unassignedCount > 0) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF151E18),
          title: Text(
            'Définir « ${plan.name} » par défaut ?',
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            'Cette formule sera appliquée automatiquement aux $unassignedCount restaurant(s) sans formule spécifique sélectionnée (ainsi qu\'à tout nouveau restaurant).',
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.star_rounded, size: 18),
              label: const Text('Appliquer par défaut'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emeraldGreen,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    try {
      final updatedCount = await RestaurantPlansService.setDefaultPlan(
        plan.id,
        applyToUnassignedRestaurants: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.emeraldGreen,
            content: Text(
              updatedCount > 0
                  ? '« ${plan.name} » définie par défaut et appliquée à $updatedCount restaurant(s).'
                  : '« ${plan.name} » définie comme formule par défaut.',
            ),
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

  Widget _buildDefaultPlanBanner({
    required RestaurantPlanModel? defaultPlan,
    required List<RestaurantPlanModel> plans,
    required int unassignedCount,
    required Map<String, int> countByPlan,
  }) {
    if (defaultPlan != null) {
      final otherPlans = plans.where((p) => p.id != defaultPlan.id).toList();
      final assignedToDefault = countByPlan[defaultPlan.id] ?? 0;
      return GlassContainer(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 14,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.star_rounded,
                    color: AppTheme.emeraldGreen,
                    size: 20,
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Formule par défaut : ',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        RestaurantPlanBadge.fromPlan(defaultPlan, compact: true),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_commissionSummary(defaultPlan)} • ${defaultPlan.formatSubscriptionLabelFr()} • $unassignedCount restaurant(s) sans formule sélectionnée utilisent automatiquement cette formule.',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (otherPlans.isNotEmpty)
                  PopupMenuButton<RestaurantPlanModel>(
                    tooltip: 'Changer la formule par défaut',
                    color: const Color(0xFF151E18),
                    onSelected: (selected) =>
                        _setAsDefault(selected, unassignedCount),
                    itemBuilder: (ctx) => otherPlans
                        .map(
                          (p) => PopupMenuItem<RestaurantPlanModel>(
                            value: p,
                            child: Text(
                              '${p.name} — ${_commissionSummary(p)}',
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.swap_horiz, size: 17, color: Colors.white70),
                          SizedBox(width: 6),
                          Text(
                            'Changer',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ElevatedButton.icon(
                  onPressed: () => PlanEditorDialog.show(
                    context,
                    initialPlan: defaultPlan,
                    assignedRestaurantsCount: assignedToDefault,
                    unassignedRestaurantsCount: unassignedCount,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Modifier la formule par défaut'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.emeraldGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.amberAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Colors.amberAccent,
                size: 22,
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Text(
                  'Aucune formule par défaut configurée. Actuellement, $unassignedCount restaurant(s) sans formule sélectionnée utilisent le barème système Standard (22 %).',
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (plans.isNotEmpty)
                PopupMenuButton<RestaurantPlanModel>(
                  tooltip: 'Choisir un palier existant par défaut',
                  color: const Color(0xFF151E18),
                  onSelected: (selected) =>
                      _setAsDefault(selected, unassignedCount),
                  itemBuilder: (ctx) => plans
                      .map(
                        (p) => PopupMenuItem<RestaurantPlanModel>(
                          value: p,
                          child: Text(
                            '${p.name} — ${_commissionSummary(p)}',
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.amberAccent),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.star_outline, size: 17, color: Colors.amberAccent),
                        SizedBox(width: 6),
                        Text(
                          'Désigner un palier',
                          style: TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ElevatedButton.icon(
                onPressed: () {
                  final starter = RestaurantPlanModel.defaultStarterPlans()
                      .first
                      .copyWith(id: '', isDefault: true, sortOrder: plans.length);
                  PlanEditorDialog.show(
                    context,
                    initialPlan: starter,
                    unassignedRestaurantsCount: unassignedCount,
                    nextSortOrder: plans.length,
                  );
                },
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Créer la formule par défaut'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amberAccent,
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _duplicatePlan(RestaurantPlanModel source, int nextOrder) async {
    final copy = source.copyWith(
      id: '',
      name: '${source.name} (Copie)',
      badgeLabel: '${source.displayBadgeLabel} +',
      isDefault: false,
      sortOrder: nextOrder,
    );
    await PlanEditorDialog.show(context, initialPlan: copy, nextSortOrder: nextOrder);
  }

  Future<void> _confirmDelete(RestaurantPlanModel plan, int assignedCount) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151E18),
        title: Text(
          'Supprimer « ${plan.name} » ?',
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          assignedCount > 0
              ? '$assignedCount restaurant(s) utilisent actuellement ce palier. Ils seront détachés du palier (leurs taux de commission actuels seront conservés jusqu\'à modification).'
              : 'Cette action est définitive.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await RestaurantPlansService.deletePlan(
        plan.id,
        detachAssignedRestaurants: assignedCount > 0,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.emeraldGreen,
            content: Text('Palier « ${plan.name} » supprimé.'),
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

  Widget _kpiCard(String label, String value, IconData icon, Color color) {
    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniTag(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _infoRow(IconData icon, String text, {Color color = Colors.white70}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontSize: 12.2, height: 1.28),
            ),
          ),
        ],
      ),
    );
  }

  String _stripeShortLabel(String mode) {
    switch (RestaurantFeeShareRule.normalizeStripeFeeMode(mode)) {
      case StripeFeeModes.split50:
        return 'Stripe 50/50';
      case StripeFeeModes.restaurant:
        return 'Stripe 100 % resto';
      case StripeFeeModes.platform:
      default:
        return 'Stripe 100 % OpenFood';
    }
  }

  String _commissionSummary(RestaurantPlanModel p) {
    if (p.feeShareMode == FeeShareModes.fullTotal) {
      return '100 % du total reversé au resto (0 % commission)';
    }
    if (p.feeShareMode == FeeShareModes.foodOnly) {
      return '0 % commission sur les plats';
    }
    final pct = p.platformCommissionPercent % 1 == 0
        ? '${p.platformCommissionPercent.toInt()} %'
        : '${p.platformCommissionPercent.toStringAsFixed(2).replaceAll('.', ',')} %';
    if (p.platformCommissionFixed > 0) {
      return 'Commission : $pct + ${p.platformCommissionFixed.toStringAsFixed(2).replaceAll('.', ',')} € / cmd';
    }
    return 'Commission : $pct sur le panier';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 760;

        return StreamBuilder<List<RestaurantPlanModel>>(
          stream: RestaurantPlansService.watchPlans(),
          builder: (context, planSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('restaurants').snapshots(),
              builder: (context, restoSnap) {
                final plans = planSnap.data ?? const <RestaurantPlanModel>[];
                final restos = (restoSnap.data?.docs ?? const []).map((d) {
                  final m = Map<String, dynamic>.from(d.data() as Map);
                  m['id'] = d.id;
                  return RestaurantModel.fromJson(m);
                }).toList();

                final defaultPlan = RestaurantPlanHelper.resolveDefaultPlan(plans);
                final Map<String, int> countByPlan = {};
                double mrr = 0.0;
                int assignedTotal = 0;
                int unassignedCount = 0;
                int expiredCount = 0;
                int expiringSoonCount = 0;

                for (final r in restos) {
                  if (r.hasAssignedPlan) {
                    assignedTotal++;
                    countByPlan[r.planId!] = (countByPlan[r.planId!] ?? 0) + 1;
                    if (r.isPlanExpired) {
                      expiredCount++;
                    } else {
                      mrr += RestaurantPlanHelper.monthlyEquivalent(
                        r.planSubscriptionPrice,
                        r.planBillingCycle,
                      );
                      if (r.isPlanExpiringSoon) expiringSoonCount++;
                    }
                  } else {
                    unassignedCount++;
                  }
                }

                return Padding(
                  padding: EdgeInsets.all(isMobile ? 12 : 24),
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
                                'Formules & Paliers Restaurants',
                                style: TextStyle(
                                  fontSize: isMobile ? 22 : 30,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Taxes, commissions, abonnements et mise en avant sont actifs • La communication reste indicative.',
                                style: TextStyle(color: Colors.white60, fontSize: 13),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              if (plans.isEmpty)
                                OutlinedButton.icon(
                                  onPressed: _seeding ? null : _seedDefaults,
                                  icon: _seeding
                                      ? const SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppTheme.emeraldGreen,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.auto_awesome,
                                          size: 18,
                                          color: AppTheme.emeraldGreen,
                                        ),
                                  label: const Text(
                                    'Créer 3 paliers types',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: AppTheme.emeraldGreen),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              ElevatedButton.icon(
                                onPressed: () => PlanEditorDialog.show(
                                  context,
                                  nextSortOrder: plans.length,
                                ),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Nouveau palier'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.emeraldGreen,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // KPI Row
                      LayoutBuilder(
                        builder: (context, kpiBox) {
                          final narrow = kpiBox.maxWidth < 760;
                          final cards = [
                            _kpiCard(
                              'Paliers configurés',
                              '${plans.length}',
                              Icons.layers_outlined,
                              AppTheme.emeraldGreen,
                            ),
                            _kpiCard(
                              'Restos sous formule',
                              '$assignedTotal / ${restos.length}',
                              Icons.storefront_outlined,
                              Colors.lightBlueAccent,
                            ),
                            _kpiCard(
                              'MRR Abonnements (est.)',
                              '${mrr.toStringAsFixed(2).replaceAll('.', ',')} €',
                              Icons.euro_rounded,
                              Colors.amberAccent,
                            ),
                            _kpiCard(
                              'Alertes échéances',
                              '$expiredCount expiré(s) • $expiringSoonCount J-7',
                              Icons.schedule_outlined,
                              expiredCount > 0
                                  ? Colors.redAccent
                                  : (expiringSoonCount > 0
                                      ? Colors.orangeAccent
                                      : Colors.white54),
                            ),
                          ];
                          if (narrow) {
                            return Column(
                              children: cards
                                  .map((c) => Padding(
                                        padding: const EdgeInsets.only(bottom: 10),
                                        child: c,
                                      ))
                                  .toList(),
                            );
                          }
                          return Row(
                            children: cards
                                .map((c) => Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 5),
                                        child: c,
                                      ),
                                    ))
                                .toList(),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _buildDefaultPlanBanner(
                        defaultPlan: defaultPlan,
                        plans: plans,
                        unassignedCount: unassignedCount,
                        countByPlan: countByPlan,
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: planSnap.connectionState == ConnectionState.waiting
                            ? const Center(
                                child: CircularProgressIndicator(
                                  color: AppTheme.emeraldGreen,
                                ),
                              )
                            : plans.isEmpty
                                ? GlassContainer(
                                    padding: const EdgeInsets.all(28),
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.workspace_premium_outlined,
                                            color: AppTheme.emeraldGreen,
                                            size: 52,
                                          ),
                                          const SizedBox(height: 14),
                                          const Text(
                                            'Aucun palier défini pour le moment',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          const Text(
                                            'Créez vos propres formules sur-mesure ou démarrez avec 3 paliers types (Standard, Pro, Premium) entièrement modifiables.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(color: Colors.white60),
                                          ),
                                          const SizedBox(height: 18),
                                          Wrap(
                                            spacing: 12,
                                            runSpacing: 8,
                                            alignment: WrapAlignment.center,
                                            children: [
                                              ElevatedButton.icon(
                                                onPressed: _seeding ? null : _seedDefaults,
                                                icon: const Icon(Icons.auto_awesome),
                                                label: const Text('Créer Standard / Pro / Premium'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppTheme.emeraldGreen,
                                                  foregroundColor: Colors.white,
                                                ),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    PlanEditorDialog.show(context),
                                                icon: const Icon(Icons.add, color: Colors.white),
                                                label: const Text(
                                                  'Créer manuellement',
                                                  style: TextStyle(color: Colors.white),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : GridView.builder(
                                    gridDelegate:
                                        const SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 430,
                                      mainAxisExtent: 445,
                                      crossAxisSpacing: 16,
                                      mainAxisSpacing: 16,
                                    ),
                                    itemCount: plans.length,
                                    itemBuilder: (context, index) {
                                      final p = plans[index];
                                      final assigned = countByPlan[p.id] ?? 0;
                                      final accent = planBadgeColor(p.badgeColorHex);

                                      return GlassContainer(
                                        padding: const EdgeInsets.all(18),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: RestaurantPlanBadge.fromPlan(p),
                                                ),
                                                const SizedBox(width: 8),
                                                if (p.isDefault)
                                                  _miniTag('PAR DÉFAUT', AppTheme.emeraldGreen),
                                                if (!p.isActive) ...[
                                                  const SizedBox(width: 6),
                                                  _miniTag('INACTIF', Colors.redAccent),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    p.name,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 19,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                Text(
                                                  p.formatSubscriptionLabelFr(),
                                                  style: TextStyle(
                                                    color: accent,
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (p.description.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                p.description,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white60,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 12),
                                            Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(alpha: 0.04),
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: AppTheme.emeraldGreen
                                                      .withValues(alpha: 0.25),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      const Text(
                                                        'Taxes, Frais & Visibilité',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 11.5,
                                                        ),
                                                      ),
                                                      const Spacer(),
                                                      _miniTag('ACTIF', AppTheme.emeraldGreen),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 6),
                                                  _infoRow(
                                                    Icons.percent_rounded,
                                                    _commissionSummary(p),
                                                    color: Colors.white,
                                                  ),
                                                  _infoRow(
                                                    Icons.credit_card_outlined,
                                                    '${_stripeShortLabel(p.stripeFeeMode)}${p.restaurantReceivesDeliveryFee ? ' • Livraison → resto' : ''}',
                                                  ),
                                                  _infoRow(
                                                    p.featuredInApp
                                                        ? Icons.star_rounded
                                                        : Icons.sort_rounded,
                                                    'Priorité app : ${p.highlightPriority}/100${p.featuredInApp ? ' • Mis en avant' : ''}',
                                                    color: p.featuredInApp
                                                        ? Colors.amberAccent
                                                        : Colors.white70,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: Colors.amberAccent
                                                    .withValues(alpha: 0.05),
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: Colors.amberAccent
                                                      .withValues(alpha: 0.25),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      const Text(
                                                        'Communication',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 11.5,
                                                        ),
                                                      ),
                                                      const Spacer(),
                                                      _miniTag('INDICATIF', Colors.amberAccent),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 6),
                                                  _infoRow(
                                                    Icons.campaign_outlined,
                                                    '${p.communicationLevel.isNotEmpty ? p.communicationLevel : 'Non précisé'} • ${p.communicationPostsPerMonth} post(s) • ${p.communicationPushPerMonth} push / mois',
                                                  ),
                                                  if (p.communicationDetails.isNotEmpty)
                                                    Text(
                                                      p.communicationDetails,
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white54,
                                                        fontSize: 11.2,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const Spacer(),
                                            Row(
                                              children: [
                                                Icon(
                                                  Icons.storefront,
                                                  size: 14,
                                                  color: accent,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    p.isDefault
                                                        ? (assigned > 0
                                                            ? '$assigned attribué(s) • $unassignedCount par défaut'
                                                            : '$unassignedCount par défaut')
                                                        : '$assigned restaurant(s)',
                                                    style: const TextStyle(
                                                      color: Colors.white70,
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                if (!p.isDefault)
                                                  IconButton(
                                                    tooltip: 'Définir par défaut',
                                                    onPressed: () =>
                                                        _setAsDefault(
                                                      p,
                                                      unassignedCount,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.star_outline,
                                                      color: Colors.amberAccent,
                                                      size: 19,
                                                    ),
                                                  ),
                                                IconButton(
                                                  tooltip: 'Dupliquer',
                                                  onPressed: () =>
                                                      _duplicatePlan(p, plans.length),
                                                  icon: const Icon(
                                                    Icons.copy_outlined,
                                                    color: Colors.white70,
                                                    size: 18,
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Modifier',
                                                  onPressed: () => PlanEditorDialog.show(
                                                    context,
                                                    initialPlan: p,
                                                    assignedRestaurantsCount: assigned,
                                                    unassignedRestaurantsCount: unassignedCount,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    color: AppTheme.emeraldGreen,
                                                    size: 19,
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Supprimer',
                                                  onPressed: () =>
                                                      _confirmDelete(p, assigned),
                                                  icon: const Icon(
                                                    Icons.delete_outline,
                                                    color: Colors.redAccent,
                                                    size: 19,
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
  }
}
