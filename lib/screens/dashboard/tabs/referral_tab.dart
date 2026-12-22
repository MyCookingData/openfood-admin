import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

enum _ReferralFilter { all, pending, rewarded }

class ReferralTab extends StatefulWidget {
  const ReferralTab({super.key});

  @override
  State<ReferralTab> createState() => _ReferralTabState();
}

class _ReferralTabState extends State<ReferralTab> {
  final _minPurchaseCtrl = TextEditingController();
  final _rewardAmountCtrl = TextEditingController();
  final _refereeRewardCtrl = TextEditingController();
  final _voucherMinCtrl = TextEditingController();
  final _validityDaysCtrl = TextEditingController();
  final _maxRewardsCtrl = TextEditingController();

  bool _isLoadingConfig = true;
  bool _isSavingConfig = false;
  bool _isEnabled = true;
  String _triggerOnStatus = 'delivered';
  DateTime? _updatedAt;
  String _updatedBy = '';

  _ReferralFilter _filter = _ReferralFilter.all;
  String _searchQuery = '';

  DocumentReference<Map<String, dynamic>> get _configRef =>
      FirebaseFirestore.instance
          .collection('settings')
          .doc(ReferralConfigModel.firestoreDocId);

  @override
  void initState() {
    super.initState();
    _loadConfig();
    for (final ctrl in [
      _minPurchaseCtrl,
      _rewardAmountCtrl,
      _refereeRewardCtrl,
      _voucherMinCtrl,
      _validityDaysCtrl,
      _maxRewardsCtrl,
    ]) {
      ctrl.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _minPurchaseCtrl.dispose();
    _rewardAmountCtrl.dispose();
    _refereeRewardCtrl.dispose();
    _voucherMinCtrl.dispose();
    _validityDaysCtrl.dispose();
    _maxRewardsCtrl.dispose();
    super.dispose();
  }

  void _applyConfig(ReferralConfigModel cfg) {
    _isEnabled = cfg.isEnabled;
    _triggerOnStatus = cfg.triggerOnStatus;
    _updatedAt = cfg.updatedAt;
    _updatedBy = cfg.updatedBy;
    _minPurchaseCtrl.text = cfg.minPurchaseAmount.toStringAsFixed(2);
    _rewardAmountCtrl.text = cfg.rewardVoucherAmount.toStringAsFixed(2);
    _refereeRewardCtrl.text = cfg.refereeRewardAmount.toStringAsFixed(2);
    _voucherMinCtrl.text = cfg.voucherMinOrderAmount.toStringAsFixed(2);
    _validityDaysCtrl.text = cfg.voucherValidityDays.toString();
    _maxRewardsCtrl.text = cfg.maxRewardsPerReferrer?.toString() ?? '';
  }

  Future<void> _loadConfig() async {
    setState(() => _isLoadingConfig = true);
    try {
      final snap = await _configRef.get();
      if (!mounted) return;
      final cfg = (snap.exists && snap.data() != null)
          ? ReferralConfigModel.fromJson(snap.data())
          : ReferralConfigModel.defaults;
      setState(() {
        _applyConfig(cfg);
        _isLoadingConfig = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applyConfig(ReferralConfigModel.defaults);
        _isLoadingConfig = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible de charger la config parrainage : $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  double _parseDouble(TextEditingController c, double fallback) {
    final cleaned = c.text.trim().replaceAll(',', '.');
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed < 0) return fallback;
    return parsed;
  }

  int _parseInt(TextEditingController c, int fallback) {
    final parsed = int.tryParse(c.text.trim());
    if (parsed == null || parsed < 0) return fallback;
    return parsed;
  }

  Future<void> _saveConfig() async {
    if (_isSavingConfig) return;
    final minPurchase = _parseDouble(_minPurchaseCtrl, -1);
    final rewardAmount = _parseDouble(_rewardAmountCtrl, -1);
    final refereeReward = _parseDouble(_refereeRewardCtrl, 0);
    final voucherMin = _parseDouble(_voucherMinCtrl, 0);
    final validityDays = _parseInt(_validityDaysCtrl, 90);
    final maxRewardsRaw = _maxRewardsCtrl.text.trim();
    final maxRewards =
        maxRewardsRaw.isEmpty ? null : int.tryParse(maxRewardsRaw);

    if (minPurchase < 0 || rewardAmount < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Veuillez saisir des montants valides (≥ 0 €).'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isSavingConfig = true);
    try {
      final author = FirebaseAuth.instance.currentUser?.email ?? 'Admin';
      final cfg = ReferralConfigModel(
        isEnabled: _isEnabled,
        minPurchaseAmount: double.parse(minPurchase.toStringAsFixed(2)),
        rewardVoucherAmount: double.parse(rewardAmount.toStringAsFixed(2)),
        refereeRewardAmount: double.parse(refereeReward.toStringAsFixed(2)),
        voucherMinOrderAmount: double.parse(voucherMin.toStringAsFixed(2)),
        voucherValidityDays: validityDays,
        maxRewardsPerReferrer:
            (maxRewards != null && maxRewards > 0) ? maxRewards : null,
        triggerOnStatus: _triggerOnStatus,
        updatedBy: author,
      );
      await _configRef.set(
        {
          ...cfg.toJson(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (!mounted) return;
      setState(() {
        _updatedAt = DateTime.now();
        _updatedBy = author;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Paramètres de parrainage enregistrés !',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur sauvegarde : $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSavingConfig = false);
    }
  }

  String _formatDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 750;
        final pad = isMobile ? 12.0 : 24.0;

        if (_isLoadingConfig) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(isMobile),
              const SizedBox(height: 16),
              _buildSettingsCard(isMobile),
              const SizedBox(height: 24),
              _buildTrackingSection(isMobile),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(bool isMobile) {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.card_giftcard_rounded,
                  color: AppTheme.emeraldGreen,
                  size: 26,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Programme de Parrainage',
                    style: TextStyle(
                      fontSize: isMobile ? 20 : 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _updatedAt != null
                  ? 'Dernière modification le ${_formatDate(_updatedAt!)}${_updatedBy.isNotEmpty ? " par $_updatedBy" : ""}'
                  : 'Configurez les seuils, montants de bons et suivez les parrainages clients.',
              style: const TextStyle(color: Colors.white54, fontSize: 12.5),
            ),
          ],
        ),
        ElevatedButton.icon(
          onPressed: _isSavingConfig ? null : _saveConfig,
          icon: _isSavingConfig
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.save_rounded, size: 18),
          label: Text(isMobile ? 'Enregistrer' : 'Enregistrer les paramètres'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.emeraldGreen,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 14 : 20,
              vertical: 12,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsCard(bool isMobile) {
    final previewMin = _parseDouble(_minPurchaseCtrl, 15.0);
    final previewReward = _parseDouble(_rewardAmountCtrl, 2.0);
    final previewReferee = _parseDouble(_refereeRewardCtrl, 0.0);
    final previewValidity = _parseInt(_validityDaysCtrl, 90);
    final previewTrigger = _triggerOnStatus == 'accepted'
        ? 'acceptée par le restaurant'
        : 'livrée';

    return GlassContainer(
      padding: EdgeInsets.all(isMobile ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppTheme.emeraldGreen,
            value: _isEnabled,
            onChanged: (val) => setState(() => _isEnabled = val),
            title: const Text(
              'Activer le programme de parrainage',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15.5),
            ),
            subtitle: Text(
              _isEnabled
                  ? 'Visible dans le profil et l\'inscription de l\'application mobile.'
                  : 'Masqué temporairement ; aucun nouveau parrainage ou bon ne sera émis.',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ),
          const Divider(color: Colors.white12, height: 22),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _numberField(
                controller: _minPurchaseCtrl,
                label: 'Achat minimum filleul (€)',
                helper: 'Défaut : 15,00 €',
                width: isMobile ? double.infinity : 230,
              ),
              _numberField(
                controller: _rewardAmountCtrl,
                label: 'Bon offert au parrain (€)',
                helper: 'Défaut : 2,00 €',
                width: isMobile ? double.infinity : 230,
              ),
              _numberField(
                controller: _refereeRewardCtrl,
                label: 'Bon offert au filleul (€, opt.)',
                helper: '0 = aucun bon filleul',
                width: isMobile ? double.infinity : 230,
              ),
              _numberField(
                controller: _voucherMinCtrl,
                label: 'Min. commande pour le bon (€)',
                helper: '0 = sans minimum',
                width: isMobile ? double.infinity : 230,
              ),
              _numberField(
                controller: _validityDaysCtrl,
                label: 'Validité du bon (jours)',
                helper: '0 = illimitée',
                width: isMobile ? double.infinity : 230,
              ),
              _numberField(
                controller: _maxRewardsCtrl,
                label: 'Plafond récompenses / parrain',
                helper: 'Vide = illimité',
                width: isMobile ? double.infinity : 230,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Moment de validation de la récompense',
            style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('À la livraison (recommandé)'),
                selected: _triggerOnStatus == 'delivered',
                selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.22),
                backgroundColor: Colors.white10,
                labelStyle: TextStyle(
                  color: _triggerOnStatus == 'delivered' ? AppTheme.emeraldGreen : Colors.white70,
                  fontWeight: _triggerOnStatus == 'delivered' ? FontWeight.bold : FontWeight.normal,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: _triggerOnStatus == 'delivered' ? AppTheme.emeraldGreen : Colors.white24,
                ),
                onSelected: (_) => setState(() => _triggerOnStatus = 'delivered'),
              ),
              ChoiceChip(
                label: const Text('À l\'acceptation restaurant'),
                selected: _triggerOnStatus == 'accepted',
                selectedColor: Colors.amberAccent.withValues(alpha: 0.2),
                backgroundColor: Colors.white10,
                labelStyle: TextStyle(
                  color: _triggerOnStatus == 'accepted' ? Colors.amberAccent : Colors.white70,
                  fontWeight: _triggerOnStatus == 'accepted' ? FontWeight.bold : FontWeight.normal,
                  fontSize: 12.5,
                ),
                side: BorderSide(
                  color: _triggerOnStatus == 'accepted' ? Colors.amberAccent : Colors.white24,
                ),
                onSelected: (_) => setState(() => _triggerOnStatus = 'accepted'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.emeraldGreen.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.auto_awesome, color: AppTheme.emeraldGreen, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Règle active : Parrainer un nouveau client réalisant au moins '
                    '${ReferralConfigModel.formatAmountFr(previewMin)} d\'achat (commande $previewTrigger) '
                    'débloque un bon de ${ReferralConfigModel.formatAmountFr(previewReward)} pour le parrain'
                    '${previewReferee > 0 ? " et ${ReferralConfigModel.formatAmountFr(previewReferee)} pour le filleul" : ""}'
                    '${previewValidity > 0 ? " (valable $previewValidity jours)" : " (validité illimitée)"}. '
                    'Financement 100 % OpenFood.',
                    style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required String helper,
    required double width,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          helperText: helper,
          labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
          helperStyle: const TextStyle(color: Colors.white38, fontSize: 11),
          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
        ),
      ),
    );
  }

  Widget _buildTrackingSection(bool isMobile) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('referrals').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return GlassContainer(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Erreur chargement parrainages : ${snapshot.error}',
              style: const TextStyle(color: Colors.redAccent),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
            ),
          );
        }

        final allRecords = snapshot.data!.docs
            .map((d) => ReferralRecordModel.fromJson(d.data(), id: d.id))
            .toList()
          ..sort((a, b) => (b.createdAt ?? DateTime(2000))
              .compareTo(a.createdAt ?? DateTime(2000)));

        final pendingCount = allRecords.where((r) => r.isPending).length;
        final rewardedList = allRecords.where((r) => r.isRewarded).toList();
        final totalIssuedAmount = rewardedList.fold<double>(
          0.0,
          (sum, r) => sum + r.rewardVoucherAmount,
        );

        final query = _searchQuery.trim().toLowerCase();
        final filtered = allRecords.where((r) {
          final matchesStatus = switch (_filter) {
            _ReferralFilter.pending => r.isPending,
            _ReferralFilter.rewarded => r.isRewarded,
            _ReferralFilter.all => true,
          };
          if (!matchesStatus) return false;
          if (query.isEmpty) return true;
          return r.referrerName.toLowerCase().contains(query) ||
              r.referrerEmail.toLowerCase().contains(query) ||
              r.refereeName.toLowerCase().contains(query) ||
              r.refereeEmail.toLowerCase().contains(query) ||
              r.referralCode.toLowerCase().contains(query) ||
              (r.referrerPromoCode ?? '').toLowerCase().contains(query);
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Suivi des parrainages',
              style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _kpiCard('Total parrainages', '${allRecords.length}', Icons.people_outline, Colors.blueAccent, isMobile),
                _kpiCard('En attente', '$pendingCount', Icons.hourglass_bottom_rounded, Colors.amberAccent, isMobile),
                _kpiCard('Validés', '${rewardedList.length}', Icons.verified_rounded, AppTheme.emeraldGreen, isMobile),
                _kpiCard(
                  'Bons émis',
                  ReferralConfigModel.formatAmountFr(totalIssuedAmount),
                  Icons.confirmation_number_outlined,
                  Colors.purpleAccent,
                  isMobile,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: isMobile ? double.infinity : 320,
                  child: TextField(
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search, color: Colors.white54, size: 18),
                      hintText: 'Rechercher parrain, filleul, code...',
                      hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                _filterChip(_ReferralFilter.all, 'Tous (${allRecords.length})'),
                _filterChip(_ReferralFilter.pending, 'En attente ($pendingCount)'),
                _filterChip(_ReferralFilter.rewarded, 'Récompensés (${rewardedList.length})'),
              ],
            ),
            const SizedBox(height: 14),
            if (filtered.isEmpty)
              const GlassContainer(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'Aucun parrainage enregistré pour le moment.',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, idx) => _buildRecordCard(filtered[idx]),
              ),
          ],
        );
      },
    );
  }

  Widget _kpiCard(
    String label,
    String value,
    IconData icon,
    Color color,
    bool isMobile,
  ) {
    return SizedBox(
      width: isMobile ? 160 : 210,
      child: GlassContainer(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(_ReferralFilter value, String label) {
    final selected = _filter == value;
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
      side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white24),
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _buildRecordCard(ReferralRecordModel r) {
    final badgeColor = r.isRewarded ? AppTheme.emeraldGreen : Colors.amberAccent;
    final badgeLabel = r.isRewarded ? 'Récompensé' : 'En attente';

    return GlassContainer(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${r.referrerName.isNotEmpty ? r.referrerName : r.referrerEmail}  →  ${r.refereeName.isNotEmpty ? r.refereeName : r.refereeEmail}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(color: badgeColor, fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Code parrain : ${r.referralCode}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              if (r.refereeEmail.isNotEmpty)
                Text(
                  'Filleul : ${r.refereeEmail}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              if (r.qualifyingOrderAmount != null)
                Text(
                  'Achat qualifiant : ${ReferralConfigModel.formatAmountFr(r.qualifyingOrderAmount!)}',
                  style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.w600),
                )
              else
                Text(
                  'Seuil requis : ${ReferralConfigModel.formatAmountFr(r.minPurchaseAmount)}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              if (r.referrerPromoCode != null)
                Text(
                  'Bon émis : ${r.referrerPromoCode} (${ReferralConfigModel.formatAmountFr(r.rewardVoucherAmount)})',
                  style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              if (r.createdAt != null)
                Text(
                  _formatDate(r.createdAt!),
                  style: const TextStyle(color: Colors.white38, fontSize: 11.5),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
