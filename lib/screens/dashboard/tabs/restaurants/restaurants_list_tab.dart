import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_container.dart';
import '../../../../widgets/ovh_image_upload_field.dart';
import '../../../../widgets/restaurant_lifecycle_dialogs.dart';
import '../../../../widgets/restaurant_plan_badge.dart';
import '../../../../services/restaurant_plans_service.dart';
import 'restaurant_details_page.dart';

class RestaurantsListTab extends StatefulWidget {
  const RestaurantsListTab({super.key});

  @override
  State<RestaurantsListTab> createState() => _RestaurantsListTabState();
}

class _RestaurantsListTabState extends State<RestaurantsListTab> {
  String _visibilityFilter = 'all';
  String _planFilter = 'all';

  void _showAddRestaurantDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const _AddRestaurantDialog(),
    );
  }

  void _navigateToDetails(BuildContext context, RestaurantModel resto) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => RestaurantDetailsPage(restaurant: resto),
      ),
    );
  }

  Widget _buildFilterChip(String id, String label, int count, Color color) {
    final selected = _visibilityFilter == id;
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
      onSelected: (_) => setState(() => _visibilityFilter = id),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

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
                    'Gestion des Restaurants',
                    style: TextStyle(
                      fontSize: isMobile ? 22 : 32,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddRestaurantDialog(context),
                    icon: const Icon(Icons.add, size: 18),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
                    ),
                    label: Text(isMobile ? 'Nouveau' : 'Nouveau Restaurant'),
                  )
                ],
              ),
              const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('restaurants').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent)),
                  );
                }

                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const GlassContainer(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('Aucun restaurant partenaire trouvé', style: TextStyle(color: Colors.white70, fontSize: 18)),
                    ),
                  );
                }

                final allRestaurants = snapshot.data!.docs.map((doc) {
                  final data = Map<String, dynamic>.from(doc.data() as Map);
                  data['id'] = doc.id;
                  return RestaurantModel.fromJson(data);
                }).toList();

                final visibleCount = allRestaurants.where((r) => r.isVisibleToCustomers).length;
                final disabledCount = allRestaurants.length - visibleCount;
                final expiredPlansCount = allRestaurants.where((r) => r.isPlanExpired).length;
                final noPlanCount = allRestaurants.where((r) => !r.hasAssignedPlan).length;

                return StreamBuilder<List<RestaurantPlanModel>>(
                  stream: RestaurantPlansService.watchPlans(),
                  builder: (context, planSnap) {
                    final plans = planSnap.data ?? const <RestaurantPlanModel>[];
                    final defaultPlan = RestaurantPlanHelper.resolveDefaultPlan(plans);

                    final restaurants = allRestaurants.where((r) {
                      if (_visibilityFilter == 'visible' && !r.isVisibleToCustomers) return false;
                      if (_visibilityFilter == 'disabled' && r.isVisibleToCustomers) return false;

                      if (_planFilter == 'none') return !r.hasAssignedPlan;
                      if (_planFilter == 'expired') return r.isPlanExpired;
                      if (_planFilter != 'all') return r.planId == _planFilter;
                      return true;
                    }).toList();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            _buildFilterChip('all', 'Tous', allRestaurants.length, Colors.white),
                            _buildFilterChip('visible', 'Visibles clients', visibleCount, AppTheme.emeraldGreen),
                            _buildFilterChip('disabled', 'Désactivés (cachés)', disabledCount, Colors.orangeAccent),
                          ],
                        ),
                        if (plans.isNotEmpty || expiredPlansCount > 0) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _buildPlanFilterChip('all', 'Tous les paliers', Colors.white70),
                              ...plans.map((p) {
                                final cnt = allRestaurants.where((r) => r.planId == p.id).length;
                                return _buildPlanFilterChip(
                                  p.id,
                                  '${p.displayBadgeLabel} ($cnt)',
                                  planBadgeColor(p.badgeColorHex),
                                );
                              }),
                              if (noPlanCount > 0)
                                _buildPlanFilterChip(
                                  'none',
                                  defaultPlan != null
                                      ? 'Par défaut : ${defaultPlan.displayBadgeLabel} ($noPlanCount)'
                                      : 'Par défaut ($noPlanCount)',
                                  defaultPlan != null
                                      ? planBadgeColor(defaultPlan.badgeColorHex)
                                      : Colors.blueGrey,
                                ),
                              if (expiredPlansCount > 0)
                                _buildPlanFilterChip('expired', 'Expirés ($expiredPlansCount)', Colors.redAccent),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        Expanded(
                          child: restaurants.isEmpty
                              ? const GlassContainer(
                                  padding: EdgeInsets.all(24),
                                  child: Center(
                                    child: Text('Aucun restaurant dans cette catégorie', style: TextStyle(color: Colors.white70, fontSize: 16)),
                                  ),
                                )
                              : GridView.builder(
                                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 350,
                                    mainAxisExtent: 360,
                                    crossAxisSpacing: 16,
                                    mainAxisSpacing: 16,
                                  ),
                                  itemCount: restaurants.length,
                                  itemBuilder: (context, index) {
                                    final rawResto = restaurants[index];
                                    final resto = rawResto.withResolvedDefaultPlan(defaultPlan);
                                    final bool isHidden = !resto.isVisibleToCustomers;
                                    final bool isTempClosed = resto.isVisibleToCustomers && resto.status == 'inactif';
                                    final Color badgeColor = isHidden
                                        ? Colors.redAccent
                                        : (isTempClosed ? Colors.orangeAccent : AppTheme.emeraldGreen);
                                    final String badgeLabel = isHidden
                                        ? 'Désactivé (caché)'
                                        : (isTempClosed ? 'Fermé temp.' : 'Actif');
                                    final effectiveRule = resto.effectiveFeeShareRule;
                                    final commPct = effectiveRule.feeShareMode == FeeShareModes.commission
                                        ? '${effectiveRule.platformCommissionPercent % 1 == 0 ? effectiveRule.platformCommissionPercent.toInt() : effectiveRule.platformCommissionPercent.toStringAsFixed(1)} %'
                                        : '0 %';
                                    final subLabel = resto.planSubscriptionPrice > 0 && !resto.isPlanExpired
                                        ? RestaurantPlanHelper.formatPriceLabelFr(resto.planSubscriptionPrice, resto.planBillingCycle)
                                        : null;
                                    final validityLabel = resto.hasAssignedPlan
                                        ? RestaurantPlanHelper.formatValidityFr(
                                            durationType: resto.planDurationType,
                                            expiresAt: resto.planExpiresAt,
                                          )
                                        : (defaultPlan != null
                                            ? 'Par défaut • ${defaultPlan.name}'
                                            : 'Barème standard');
                                    final validityColor = resto.isPlanExpired
                                        ? Colors.redAccent
                                        : (resto.isPlanExpiringSoon ? Colors.orangeAccent : Colors.white54);

                                    return InkWell(
                                      onTap: () => _navigateToDetails(context, resto),
                                      borderRadius: BorderRadius.circular(16),
                                      child: GlassContainer(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  Opacity(
                                                    opacity: isHidden ? 0.5 : 1.0,
                                                    child: ClipRRect(
                                                      borderRadius: BorderRadius.circular(8),
                                                      child: resto.imageUrl.isNotEmpty
                                                          ? Image.network(
                                                              resto.imageUrl,
                                                              width: double.infinity,
                                                              fit: BoxFit.cover,
                                                              errorBuilder: (context, error, stackTrace) => _fallbackImage(),
                                                            )
                                                          : _fallbackImage(),
                                                    ),
                                                  ),
                                                  if (isHidden)
                                                    Positioned(
                                                      top: 8,
                                                      left: 8,
                                                      child: Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                        decoration: BoxDecoration(
                                                          color: Colors.black.withValues(alpha: 0.78),
                                                          borderRadius: BorderRadius.circular(8),
                                                          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.6)),
                                                        ),
                                                        child: const Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Icon(Icons.visibility_off, color: Colors.redAccent, size: 13),
                                                            SizedBox(width: 4),
                                                            Text(
                                                              'Caché aux clients',
                                                              style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  Positioned(
                                                    top: 8,
                                                    right: 8,
                                                    child: RestaurantPlanBadge.fromRestaurant(
                                                      resto,
                                                      compact: true,
                                                      solidBackground: true,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    resto.name,
                                                    style: const TextStyle(
                                                      fontSize: 17,
                                                      fontWeight: FontWeight.bold,
                                                      color: Colors.white,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (resto.effectiveFeaturedInApp)
                                                  const Tooltip(
                                                    message: 'Mis en avant dans l\'app',
                                                    child: Icon(Icons.star_rounded, color: Colors.amberAccent, size: 18),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                const Icon(Icons.location_on, color: Colors.white54, size: 15),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    resto.zone.isNotEmpty ? resto.zone : 'Zone inconnue',
                                                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: badgeColor.withValues(alpha: 0.18),
                                                    borderRadius: BorderRadius.circular(8),
                                                  ),
                                                  child: Text(badgeLabel, style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.w600)),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Row(
                                              children: [
                                                Text(
                                                  'Comm. $commPct',
                                                  style: const TextStyle(
                                                    color: AppTheme.emeraldGreen,
                                                    fontSize: 11.2,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                if (subLabel != null) ...[
                                                  const Text(' • ', style: TextStyle(color: Colors.white38, fontSize: 11)),
                                                  Text(
                                                    subLabel,
                                                    style: const TextStyle(color: Colors.white70, fontSize: 11.2, fontWeight: FontWeight.w600),
                                                  ),
                                                ],
                                                const Spacer(),
                                                Flexible(
                                                  child: Text(
                                                    validityLabel,
                                                    style: TextStyle(color: validityColor, fontSize: 10.5, fontWeight: FontWeight.w600),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    onPressed: () => RestaurantLifecycleDialogs.confirmAndToggleDisabled(context, resto),
                                                    icon: Icon(
                                                      isHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                                      size: 15,
                                                    ),
                                                    label: Text(
                                                      isHidden ? 'Réactiver' : 'Désactiver',
                                                      style: const TextStyle(fontSize: 12),
                                                    ),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor: isHidden ? AppTheme.emeraldGreen : Colors.orangeAccent,
                                                      side: BorderSide(
                                                        color: (isHidden ? AppTheme.emeraldGreen : Colors.orangeAccent).withValues(alpha: 0.5),
                                                      ),
                                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                IconButton(
                                                  tooltip: 'Supprimer (si aucune vente)',
                                                  onPressed: () => RestaurantLifecycleDialogs.confirmAndDeleteRestaurant(context, resto),
                                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                                  style: IconButton.styleFrom(
                                                    backgroundColor: Colors.redAccent.withValues(alpha: 0.12),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  },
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

  Widget _buildPlanFilterChip(String id, String label, Color color) {
    final selected = _planFilter == id;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: color.withValues(alpha: 0.22),
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      labelStyle: TextStyle(
        color: selected ? color : Colors.white60,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 11.5,
      ),
      side: BorderSide(color: selected ? color : Colors.white12),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _planFilter = id),
    );
  }

  Widget _fallbackImage() {
    return Container(
      color: Colors.black26,
      child: const Icon(Icons.restaurant, color: Colors.white54, size: 50),
    );
  }
}

class _AddRestaurantDialog extends StatefulWidget {
  const _AddRestaurantDialog();

  @override
  State<_AddRestaurantDialog> createState() => _AddRestaurantDialogState();
}

class _AddRestaurantDialogState extends State<_AddRestaurantDialog> {
  final _nameCtrl = TextEditingController();
  final _imgCtrl = TextEditingController();
  final _typeCtrl = TextEditingController(text: 'Fusion');
  final _zoneCtrl = TextEditingController(text: 'Schoelcher');
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _stripeAccCtrl = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _imgCtrl.dispose();
    _typeCtrl.dispose();
    _zoneCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _stripeAccCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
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

    setState(() => _isLoading = true);
    try {
      final docRef = FirebaseFirestore.instance.collection('restaurants').doc();
      final defaultPlan = await RestaurantPlansService.fetchDefaultPlan();
      final newResto = RestaurantModel(
        id: docRef.id,
        name: _nameCtrl.text.trim(),
        imageUrl: _imgCtrl.text.trim(),
        rating: 5.0,
        status: 'actif',
        type: _typeCtrl.text.trim(),
        zone: _zoneCtrl.text.trim(),
        lat: double.tryParse(_latCtrl.text) ?? 14.6415,
        lng: double.tryParse(_lngCtrl.text) ?? -61.0242,
        facebook: '',
        instagram: '',
        tiktok: '',
        stripeAccountId: stripeAccountId.isNotEmpty ? stripeAccountId : null,
      );
      final payload = newResto.toJson();
      if (defaultPlan != null) {
        payload.addAll(
          RestaurantPlansService.buildDefaultPlanUnassignedUpdateMap(defaultPlan),
        );
      }
      await docRef.set(payload);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur : $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: const Text('Nouveau Restaurant', style: TextStyle(color: Colors.white)),
      content: SingleChildScrollView(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildField('Nom du restaurant', _nameCtrl),
              const SizedBox(height: 8),
              OvhImageUploadField(
                label: 'Photo de Couverture (Serveur OVH)',
                controller: _imgCtrl,
                folder: 'restaurants',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _buildField('Type (ex: Fusion)', _typeCtrl)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildField('Zone (ex: Lamentin)', _zoneCtrl)),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _buildField('Latitude', _latCtrl)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildField('Longitude', _lngCtrl)),
                ],
              ),
              _buildField('ID Compte Stripe Connect (optionnel, ex: acct_123...)', _stripeAccCtrl),
              StreamBuilder<List<RestaurantPlanModel>>(
                stream: RestaurantPlansService.watchPlans(),
                builder: (context, snap) {
                  final defaultPlan = RestaurantPlanHelper.resolveDefaultPlan(
                    snap.data ?? const <RestaurantPlanModel>[],
                  );
                  if (defaultPlan == null) return const SizedBox.shrink();
                  final commText = defaultPlan.feeShareMode == FeeShareModes.commission
                      ? '${defaultPlan.platformCommissionPercent % 1 == 0 ? defaultPlan.platformCommissionPercent.toInt() : defaultPlan.platformCommissionPercent.toStringAsFixed(1)} % comm.'
                      : '0 % comm.';
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldGreen.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.emeraldGreen.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: AppTheme.emeraldGreen,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Formule par défaut appliquée : ${defaultPlan.name} ($commText • ${defaultPlan.formatSubscriptionLabelFr()})',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
          child: _isLoading 
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Ajouter'),
        ),
      ],
    );
  }

  Widget _buildField(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: TextField(
        controller: ctrl,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white54),
          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
        ),
      ),
    );
  }
}
