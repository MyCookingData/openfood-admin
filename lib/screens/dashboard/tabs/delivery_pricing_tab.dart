import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

class _TierControllers {
  final TextEditingController upToCtrl;
  final TextEditingController rateCtrl;

  _TierControllers({required double upToKm, required double pricePerKm})
      : upToCtrl = TextEditingController(text: _fmtInput(upToKm)),
        rateCtrl = TextEditingController(text: _fmtInput(pricePerKm));

  void dispose() {
    upToCtrl.dispose();
    rateCtrl.dispose();
  }
}

String _fmtInput(double value) {
  if (value % 1 == 0) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}

class DeliveryPricingTab extends StatefulWidget {
  const DeliveryPricingTab({super.key});

  @override
  State<DeliveryPricingTab> createState() => _DeliveryPricingTabState();
}

class _DeliveryPricingTabState extends State<DeliveryPricingTab> {
  final _baseFeeCtrl = TextEditingController();
  final _baseDistCtrl = TextEditingController();
  final _maxDistCtrl = TextEditingController();
  final _maxFeeCtrl = TextEditingController();
  final _globalFreeThreshCtrl = TextEditingController();

  bool _smallOrderEnabled = true;
  final _smallOrderThresholdCtrl = TextEditingController();
  final _smallOrderFeeCtrl = TextEditingController();
  final _serviceFeePercentCtrl = TextEditingController();

  bool _surgeEnabled = false;
  final _surgeLabelCtrl = TextEditingController();
  final _surgeFixedCtrl = TextEditingController();
  final _surgeMultiplierCtrl = TextEditingController();

  final List<_TierControllers> _tierRows = [];

  // Simulator controls
  double _simDistanceKm = 3.5;
  final _simSubtotalCtrl = TextEditingController(text: '12.00');
  bool _simClickAndCollect = false;

  bool _isLoading = true;
  bool _isSaving = false;
  DateTime? _lastUpdatedAt;
  String? _lastUpdatedBy;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _baseFeeCtrl.dispose();
    _baseDistCtrl.dispose();
    _maxDistCtrl.dispose();
    _maxFeeCtrl.dispose();
    _globalFreeThreshCtrl.dispose();
    _smallOrderThresholdCtrl.dispose();
    _smallOrderFeeCtrl.dispose();
    _serviceFeePercentCtrl.dispose();
    _surgeLabelCtrl.dispose();
    _surgeFixedCtrl.dispose();
    _surgeMultiplierCtrl.dispose();
    _simSubtotalCtrl.dispose();
    for (final row in _tierRows) {
      row.dispose();
    }
    super.dispose();
  }

  void _applyModelToForm(DeliveryPricingModel model) {
    _baseFeeCtrl.text = _fmtInput(model.baseFee);
    _baseDistCtrl.text = _fmtInput(model.baseDistanceKm);
    _maxDistCtrl.text = _fmtInput(model.maxDeliveryDistanceKm);
    _maxFeeCtrl.text =
        model.maxDeliveryFee != null ? _fmtInput(model.maxDeliveryFee!) : '';
    _globalFreeThreshCtrl.text = model.globalFreeDeliveryThreshold != null
        ? _fmtInput(model.globalFreeDeliveryThreshold!)
        : '';

    _smallOrderEnabled = model.smallOrderFeeEnabled;
    _smallOrderThresholdCtrl.text = _fmtInput(model.smallOrderThreshold);
    _smallOrderFeeCtrl.text = _fmtInput(model.smallOrderFeeAmount);
    _serviceFeePercentCtrl.text = _fmtInput(model.serviceFeePercent);

    _surgeEnabled = model.surgeEnabled;
    _surgeLabelCtrl.text = model.surgeLabel;
    _surgeFixedCtrl.text = _fmtInput(model.surgeFixedAmount);
    _surgeMultiplierCtrl.text = _fmtInput(model.surgeMultiplier);

    for (final row in _tierRows) {
      row.dispose();
    }
    _tierRows.clear();
    for (final tier in model.sortedTiers) {
      _tierRows.add(_TierControllers(
        upToKm: tier.upToKm,
        pricePerKm: tier.pricePerKm,
      ));
    }

    _lastUpdatedAt = model.updatedAt;
    _lastUpdatedBy = model.updatedBy;
    _simDistanceKm = _simDistanceKm.clamp(0.0, model.maxDeliveryDistanceKm + 2.0);
  }

  double? _tryParse(TextEditingController ctrl) {
    final cleaned = ctrl.text.replaceAll(',', '.').trim();
    if (cleaned.isEmpty) return null;
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
    return parsed;
  }

  DeliveryPricingModel _buildModelFromForm({bool forSave = false}) {
    final baseFee = math.max(0.0, _tryParse(_baseFeeCtrl) ?? 2.50);
    final baseDist = math.max(0.0, _tryParse(_baseDistCtrl) ?? 2.0);
    final maxDist = math.max(baseDist, _tryParse(_maxDistCtrl) ?? 14.0);
    final maxFee = _tryParse(_maxFeeCtrl);
    final globalFree = _tryParse(_globalFreeThreshCtrl);

    final smallThresh = math.max(0.0, _tryParse(_smallOrderThresholdCtrl) ?? 15.0);
    final smallAmount = math.max(0.0, _tryParse(_smallOrderFeeCtrl) ?? 2.0);
    final servicePct = math.max(0.0, _tryParse(_serviceFeePercentCtrl) ?? 5.0);

    final surgeFixed = math.max(0.0, _tryParse(_surgeFixedCtrl) ?? 0.0);
    final surgeMult = math.max(1.0, _tryParse(_surgeMultiplierCtrl) ?? 1.0);
    final surgeLabel = _surgeLabelCtrl.text.trim().isNotEmpty
        ? _surgeLabelCtrl.text.trim()
        : 'Forte demande';

    final parsedTiers = <DeliveryDistanceTier>[];
    for (final row in _tierRows) {
      final upTo = _tryParse(row.upToCtrl);
      final rate = _tryParse(row.rateCtrl);
      if (upTo != null && upTo > 0 && rate != null && rate >= 0) {
        parsedTiers.add(DeliveryDistanceTier(upToKm: upTo, pricePerKm: rate));
      }
    }
    parsedTiers.sort((a, b) => a.upToKm.compareTo(b.upToKm));

    return DeliveryPricingModel(
      baseFee: baseFee,
      baseDistanceKm: baseDist,
      tiers: parsedTiers,
      maxDeliveryDistanceKm: maxDist,
      maxDeliveryFee: (maxFee != null && maxFee > 0) ? maxFee : null,
      globalFreeDeliveryThreshold: (globalFree != null && globalFree > 0) ? globalFree : null,
      smallOrderFeeEnabled: _smallOrderEnabled,
      smallOrderThreshold: smallThresh,
      smallOrderFeeAmount: smallAmount,
      serviceFeePercent: servicePct,
      surgeEnabled: _surgeEnabled,
      surgeFixedAmount: surgeFixed,
      surgeMultiplier: surgeMult,
      surgeLabel: surgeLabel,
      updatedAt: forSave ? DateTime.now() : _lastUpdatedAt,
      updatedBy: forSave ? FirebaseAuth.instance.currentUser?.email : _lastUpdatedBy,
    );
  }

  Future<void> _loadConfig() async {
    setState(() => _isLoading = true);
    try {
      final doc = await FirebaseFirestore.instance
          .collection(DeliveryPricingModel.collectionName)
          .doc(DeliveryPricingModel.documentId)
          .get();
      if (doc.exists && doc.data() != null) {
        _applyModelToForm(DeliveryPricingModel.fromJson(doc.data()!));
      } else {
        _applyModelToForm(DeliveryPricingModel.defaultConfig);
      }
    } catch (e) {
      _applyModelToForm(DeliveryPricingModel.defaultConfig);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible de charger les tarifs : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveConfig() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final model = _buildModelFromForm(forSave: true);
      await FirebaseFirestore.instance
          .collection(DeliveryPricingModel.collectionName)
          .doc(DeliveryPricingModel.documentId)
          .set(model.toJson());
      if (mounted) {
        setState(() => _applyModelToForm(model));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Paramètres de livraison enregistrés et synchronisés en direct !'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de l\'enregistrement : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _confirmResetDefaults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        title: const Text('Réinitialiser par défaut ?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Les champs retrouveront la grille standard OpenFood (2,50 € jusqu\'à 2 km, puis 0,80 / 0,70 / 0,60 €/km jusqu\'à 14 km). N\'oubliez pas d\'enregistrer pour appliquer.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            child: const Text('Réinitialiser', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() {
        _applyModelToForm(DeliveryPricingModel.defaultConfig);
      });
    }
  }

  void _addTierRow() {
    setState(() {
      final lastKm = _tierRows.isNotEmpty
          ? (_tryParse(_tierRows.last.upToCtrl) ?? 10.0)
          : (_tryParse(_baseDistCtrl) ?? 2.0);
      _tierRows.add(_TierControllers(upToKm: lastKm + 3.0, pricePerKm: 0.60));
    });
  }

  void _removeTierRow(int index) {
    setState(() {
      final row = _tierRows.removeAt(index);
      row.dispose();
    });
  }

  InputDecoration _inputDeco(String label, {String? suffixText, String? hintText}) {
    return InputDecoration(
      labelText: label,
      hintText: hintText,
      suffixText: suffixText,
      labelStyle: const TextStyle(color: Colors.white60, fontSize: 13),
      hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
      suffixStyle: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold),
      filled: true,
      fillColor: Colors.black26,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
      ),
    );
  }

  String _fmtEur(double value) => '${value.toStringAsFixed(2).replaceAll('.', ',')} €';

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
    }

    final previewModel = _buildModelFromForm();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 980;

        return SingleChildScrollView(
          padding: EdgeInsets.all(isMobile ? 16.0 : 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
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
                        'Tarifs & Paramètres de Livraison',
                        style: TextStyle(
                          fontSize: isMobile ? 22 : 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _lastUpdatedAt != null
                            ? 'Dernière mise à jour : ${DateFormat('dd/MM/yyyy à HH:mm').format(_lastUpdatedAt!)}${_lastUpdatedBy != null ? ' par $_lastUpdatedBy' : ''}'
                            : 'Configuration active : barème OpenFood par défaut',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isSaving ? null : _confirmResetDefaults,
                        icon: const Icon(Icons.restore, size: 18, color: Colors.white70),
                        label: const Text('Défaut', style: TextStyle(color: Colors.white70)),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isSaving ? null : _saveConfig,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.save, size: 18, color: Colors.white),
                        label: Text(
                          _isSaving ? 'Enregistrement...' : 'Enregistrer',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),

              if (isMobile) ...[
                _buildConfigColumn(previewModel),
                const SizedBox(height: 20),
                _buildSimulatorColumn(previewModel),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: _buildConfigColumn(previewModel)),
                    const SizedBox(width: 24),
                    Expanded(flex: 2, child: _buildSimulatorColumn(previewModel)),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConfigColumn(DeliveryPricingModel model) {
    return Column(
      children: [
        // 1. Tarif de base & rayon
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.delivery_dining, color: AppTheme.emeraldGreen, size: 22),
                  SizedBox(width: 10),
                  Text(
                    '1. Tarif de base & rayon maximal',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '100 % des frais de livraison calculés sont reversés au livreur à la livraison.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _baseFeeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco('Tarif de base', suffixText: '€'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _baseDistCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco('Distance incluse', suffixText: 'km'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _maxDistCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco('Rayon max de livraison', suffixText: 'km'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _maxFeeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco(
                        'Plafond max (optionnel)',
                        suffixText: '€',
                        hintText: 'Aucun',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _globalFreeThreshCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white),
                decoration: _inputDeco(
                  'Seuil global de livraison offerte (optionnel)',
                  suffixText: '€',
                  hintText: 'Laisser vide pour utiliser uniquement le seuil par restaurant',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 2. Paliers kilométriques
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.route_outlined, color: AppTheme.emeraldGreen, size: 22),
                      SizedBox(width: 10),
                      Text(
                        '2. Paliers kilométriques au-delà de la base',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: _addTierRow,
                    icon: const Icon(Icons.add_circle_outline, size: 18, color: AppTheme.emeraldGreen),
                    label: const Text('Ajouter', style: TextStyle(color: AppTheme.emeraldGreen)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Chaque palier facture un tarif au km entre la borne précédente et la borne indiquée.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 14),
              if (_tierRows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Aucun palier configuré : tarif fixe appliqué pour tout le rayon autorisé.',
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                )
              else
                ...List.generate(_tierRows.length, (idx) {
                  final prevKm = idx == 0
                      ? (_tryParse(_baseDistCtrl) ?? 2.0)
                      : (_tryParse(_tierRows[idx - 1].upToCtrl) ?? 0.0);
                  final curKm = _tryParse(_tierRows[idx].upToCtrl) ?? prevKm;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 112,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.emeraldGreen.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.3)),
                          ),
                          child: Text(
                            '${_fmtInput(prevKm)} → ${_fmtInput(curKm)} km',
                            style: const TextStyle(
                              color: AppTheme.emeraldGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _tierRows[idx].upToCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDeco('Jusqu\'à', suffixText: 'km'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _tierRows[idx].rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(color: Colors.white),
                            decoration: _inputDeco('Tarif', suffixText: '€/km'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                          tooltip: 'Supprimer ce palier',
                          onPressed: () => _removeTierRow(idx),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 3. Frais petite commande & frais de service
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.receipt_long_outlined, color: AppTheme.emeraldGreen, size: 22),
                  SizedBox(width: 10),
                  Text(
                    '3. Frais petite commande & frais de service',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Activer les frais petite commande (en livraison)',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                subtitle: const Text(
                  'Appliqué si le sous-total produits est inférieur au seuil ci-dessous.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                value: _smallOrderEnabled,
                activeTrackColor: AppTheme.emeraldGreen,
                onChanged: (v) => setState(() => _smallOrderEnabled = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _smallOrderThresholdCtrl,
                      enabled: _smallOrderEnabled,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: _smallOrderEnabled ? Colors.white : Colors.white38),
                      decoration: _inputDeco('Seuil exemption', suffixText: '€'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _smallOrderFeeCtrl,
                      enabled: _smallOrderEnabled,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: _smallOrderEnabled ? Colors.white : Colors.white38),
                      decoration: _inputDeco('Montant petite commande', suffixText: '€'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _serviceFeePercentCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco('Frais de service', suffixText: '%'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 4. Majoration temporaire
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.bolt, color: Colors.amberAccent, size: 22),
                  SizedBox(width: 10),
                  Text(
                    '4. Majoration temporaire (Pluie / Heures de pointe)',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _surgeEnabled ? 'Majoration active (${model.surgeLabel})' : 'Activer la majoration temporaire',
                  style: TextStyle(
                    color: _surgeEnabled ? Colors.amberAccent : Colors.white,
                    fontSize: 14,
                    fontWeight: _surgeEnabled ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                subtitle: const Text(
                  'Multiplie puis ajoute le supplément fixe sur les frais de livraison uniquement.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                value: _surgeEnabled,
                activeTrackColor: Colors.amber,
                onChanged: (v) => setState(() => _surgeEnabled = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _surgeLabelCtrl,
                      enabled: _surgeEnabled,
                      style: TextStyle(color: _surgeEnabled ? Colors.white : Colors.white38),
                      decoration: _inputDeco('Libellé (ex: Pluie / Rush)'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _surgeMultiplierCtrl,
                      enabled: _surgeEnabled,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: _surgeEnabled ? Colors.white : Colors.white38),
                      decoration: _inputDeco('Multiplicateur', suffixText: '×'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _surgeFixedCtrl,
                      enabled: _surgeEnabled,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: _surgeEnabled ? Colors.white : Colors.white38),
                      decoration: _inputDeco('Supplément fixe', suffixText: '+€'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSimulatorColumn(DeliveryPricingModel model) {
    final subtotal = math.max(0.0, _tryParse(_simSubtotalCtrl) ?? 12.0);
    final rawDelivery = model.calculateDeliveryFee(
      _simDistanceKm,
      isClickAndCollect: _simClickAndCollect,
      subtotalAmount: subtotal,
    );
    final outOfZone = rawDelivery < 0;
    final deliveryEur = rawDelivery > 0 ? rawDelivery : 0.0;
    final smallOrderEur = model.calculateSmallOrderFee(
      subtotalAmount: subtotal,
      isClickAndCollect: _simClickAndCollect,
      hasItems: subtotal > 0,
    );
    final serviceEur = model.calculateServiceFee(subtotal + deliveryEur + smallOrderEur);
    final totalClient = DeliveryPricingModel.roundCurrency(subtotal + deliveryEur + smallOrderEur + serviceEur);

    final sampleDistances = <double>{
      1.0,
      model.baseDistanceKm,
      3.0,
      5.0,
      8.0,
      10.0,
      12.0,
      model.maxDeliveryDistanceKm,
    }.where((d) => d > 0 && d <= model.maxDeliveryDistanceKm).toList()
      ..sort();

    return Column(
      children: [
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.calculate_outlined, color: AppTheme.emeraldGreen, size: 22),
                  SizedBox(width: 10),
                  Text(
                    'Simulateur temps réel',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Distance simulée :', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  Text(
                    '${_simDistanceKm.toStringAsFixed(1)} km',
                    style: TextStyle(
                      color: outOfZone ? Colors.redAccent : AppTheme.emeraldGreen,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _simDistanceKm.clamp(0.0, model.maxDeliveryDistanceKm + 2.0),
                min: 0.0,
                max: model.maxDeliveryDistanceKm + 2.0,
                divisions: ((model.maxDeliveryDistanceKm + 2.0) * 2).round().clamp(4, 100),
                activeColor: outOfZone ? Colors.redAccent : AppTheme.emeraldGreen,
                inactiveColor: Colors.white12,
                onChanged: (v) => setState(() => _simDistanceKm = (v * 10).round() / 10.0),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _simSubtotalCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDeco('Panier produits TTC', suffixText: '€'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilterChip(
                    label: const Text('À emporter'),
                    selected: _simClickAndCollect,
                    selectedColor: AppTheme.emeraldGreen,
                    backgroundColor: Colors.black26,
                    labelStyle: TextStyle(color: _simClickAndCollect ? Colors.black : Colors.white),
                    onSelected: (v) => setState(() => _simClickAndCollect = v),
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 28),
              _simRow('Produits TTC', _fmtEur(subtotal)),
              _simRow(
                'Livraison (100 % livreur)',
                outOfZone ? 'Hors zone (> ${_fmtInput(model.maxDeliveryDistanceKm)} km)' : _fmtEur(deliveryEur),
                valueColor: outOfZone ? Colors.redAccent : AppTheme.emeraldGreen,
              ),
              _simRow('Frais petite commande', _fmtEur(smallOrderEur)),
              _simRow(
                'Frais de service (${_fmtInput(model.serviceFeePercent)} %)',
                _fmtEur(serviceEur),
              ),
              const Divider(color: Colors.white24, height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total client estimé',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  Text(
                    outOfZone ? '-- €' : _fmtEur(totalClient),
                    style: TextStyle(
                      color: outOfZone ? Colors.redAccent : AppTheme.emeraldGreen,
                      fontWeight: FontWeight.w900,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Grille rapide par distance
        GlassContainer(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.table_chart_outlined, color: AppTheme.emeraldGreen, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Grille tarifaire résultante',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...sampleDistances.map((km) {
                final fee = model.calculateDeliveryFee(km);
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'À ${_fmtInput(km)} km',
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      Text(
                        fee < 0 ? 'Hors zone' : _fmtEur(fee),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _simRow(String label, String value, {Color valueColor = Colors.white}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Text(value, style: TextStyle(color: valueColor, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
