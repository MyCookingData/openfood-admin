import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/csv_downloader.dart';
import '../../../widgets/glass_container.dart';

enum _TaxPeriod { month, lastMonth, quarter, lastQuarter, year, all, custom }

enum _AdminTaxSubTab { summaryAndGuide, byRestaurant, journal }

enum _RestoSubTab { vatAndCharges, guide, journal }

/// Admin "Taxes & Fiscalité" assistant:
/// - Platform OpenFood view (CA3: Commissions + Service fees + optional Delivery, GMV/payout reconciliation, DAC7 per-restaurant breakdown)
/// - Drill-down Restaurant view (identical to what the Restaurateur declares on their side).
class TaxAssistantTab extends StatefulWidget {
  const TaxAssistantTab({super.key});

  @override
  State<TaxAssistantTab> createState() => _TaxAssistantTabState();
}

class _TaxAssistantTabState extends State<TaxAssistantTab> {
  late final Stream<QuerySnapshot> _ordersStream;
  late final Stream<QuerySnapshot> _restaurantsStream;

  _TaxPeriod _period = _TaxPeriod.month;
  DateTime _anchorDate = DateTime.now();
  DateTimeRange? _customRange;
  String? _selectedRestaurantId; // null => Vue Plateforme OpenFood
  TaxTerritory _territory = TaxTerritory.dromMartiniqueGuadeloupeReunion;
  PlatformDeliveryTaxMode _deliveryTaxMode = PlatformDeliveryTaxMode.mandatePassThrough;
  RestaurantTaxRegime _inspectedRegime = RestaurantTaxRegime.reelAssujettiTva;
  bool _includeInProgress = false;
  bool _includeVersementLiberatoire = false;
  bool _platformChargesVat = true;
  _AdminTaxSubTab _platformSubTab = _AdminTaxSubTab.summaryAndGuide;
  _RestoSubTab _restoSubTab = _RestoSubTab.vatAndCharges;

  @override
  void initState() {
    super.initState();
    _ordersStream = FirebaseFirestore.instance.collection('orders').snapshots();
    _restaurantsStream = FirebaseFirestore.instance.collection('restaurants').snapshots();
  }

  String _pad2(int n) => n.toString().padLeft(2, '0');
  String _fmtDate(DateTime d) => '${_pad2(d.day)}/${_pad2(d.month)}/${d.year}';
  String _fmtDateTime(DateTime d) => '${_fmtDate(d)} ${_pad2(d.hour)}:${_pad2(d.minute)}';
  String _fmtEuro(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';
  String _fmtPct(double v) => TaxDeclarationHelper.formatPercent(v);

  DateTimeRange? _activeRange() {
    final now = DateTime.now();
    switch (_period) {
      case _TaxPeriod.month:
        final start = DateTime(_anchorDate.year, _anchorDate.month, 1);
        final end = DateTime(_anchorDate.year, _anchorDate.month + 1, 0, 23, 59, 59, 999);
        return DateTimeRange(start: start, end: end);
      case _TaxPeriod.lastMonth:
        final start = DateTime(now.year, now.month - 1, 1);
        final end = DateTime(now.year, now.month, 0, 23, 59, 59, 999);
        return DateTimeRange(start: start, end: end);
      case _TaxPeriod.quarter:
        final qIdx = (_anchorDate.month - 1) ~/ 3;
        final startMonth = qIdx * 3 + 1;
        final start = DateTime(_anchorDate.year, startMonth, 1);
        final end = DateTime(_anchorDate.year, startMonth + 3, 0, 23, 59, 59, 999);
        return DateTimeRange(start: start, end: end);
      case _TaxPeriod.lastQuarter:
        final currentQ = (now.month - 1) ~/ 3;
        final prevQYear = currentQ == 0 ? now.year - 1 : now.year;
        final prevQStartMonth = currentQ == 0 ? 10 : (currentQ - 1) * 3 + 1;
        final start = DateTime(prevQYear, prevQStartMonth, 1);
        final end = DateTime(prevQYear, prevQStartMonth + 3, 0, 23, 59, 59, 999);
        return DateTimeRange(start: start, end: end);
      case _TaxPeriod.year:
        return DateTimeRange(
          start: DateTime(_anchorDate.year, 1, 1),
          end: DateTime(_anchorDate.year, 12, 31, 23, 59, 59, 999),
        );
      case _TaxPeriod.all:
        return null;
      case _TaxPeriod.custom:
        if (_customRange == null) return null;
        return DateTimeRange(
          start: DateTime(_customRange!.start.year, _customRange!.start.month, _customRange!.start.day),
          end: DateTime(_customRange!.end.year, _customRange!.end.month, _customRange!.end.day, 23, 59, 59, 999),
        );
    }
  }

  String _periodLabel(DateTimeRange? range) {
    final now = DateTime.now();
    switch (_period) {
      case _TaxPeriod.month:
        return '${DriverPayoutHelper.frenchMonthNames[_anchorDate.month - 1]} ${_anchorDate.year}';
      case _TaxPeriod.lastMonth:
        final prev = DateTime(now.year, now.month - 1, 1);
        return '${DriverPayoutHelper.frenchMonthNames[prev.month - 1]} ${prev.year}';
      case _TaxPeriod.quarter:
        final qNum = ((_anchorDate.month - 1) ~/ 3) + 1;
        return 'T$qNum ${_anchorDate.year}';
      case _TaxPeriod.lastQuarter:
        final currentQ = (now.month - 1) ~/ 3;
        final prevQYear = currentQ == 0 ? now.year - 1 : now.year;
        final prevQNum = currentQ == 0 ? 4 : currentQ;
        return 'T$prevQNum $prevQYear';
      case _TaxPeriod.year:
        return 'Année ${_anchorDate.year}';
      case _TaxPeriod.all:
        return 'Depuis le début';
      case _TaxPeriod.custom:
        if (range == null) return 'Plage personnalisée';
        return '${_fmtDate(range.start)} – ${_fmtDate(range.end)}';
    }
  }

  String _periodSlug() {
    switch (_period) {
      case _TaxPeriod.month:
        return '${_anchorDate.year}-${_pad2(_anchorDate.month)}';
      case _TaxPeriod.lastMonth:
        final prev = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
        return '${prev.year}-${_pad2(prev.month)}';
      case _TaxPeriod.quarter:
        return '${_anchorDate.year}-T${((_anchorDate.month - 1) ~/ 3) + 1}';
      case _TaxPeriod.lastQuarter:
        final now = DateTime.now();
        final currentQ = (now.month - 1) ~/ 3;
        final y = currentQ == 0 ? now.year - 1 : now.year;
        final q = currentQ == 0 ? 4 : currentQ;
        return '$y-T$q';
      case _TaxPeriod.year:
        return '${_anchorDate.year}';
      case _TaxPeriod.all:
        return 'complet';
      case _TaxPeriod.custom:
        if (_customRange == null) return 'personnalise';
        return '${_customRange!.start.year}${_pad2(_customRange!.start.month)}${_pad2(_customRange!.start.day)}_${_customRange!.end.year}${_pad2(_customRange!.end.month)}${_pad2(_customRange!.end.day)}';
    }
  }

  bool get _supportsAnchorStep =>
      _period == _TaxPeriod.month || _period == _TaxPeriod.quarter || _period == _TaxPeriod.year;

  void _stepAnchor(int delta) {
    setState(() {
      if (_period == _TaxPeriod.month) {
        _anchorDate = DateTime(_anchorDate.year, _anchorDate.month + delta, 1);
      } else if (_period == _TaxPeriod.quarter) {
        _anchorDate = DateTime(_anchorDate.year, _anchorDate.month + (delta * 3), 1);
      } else if (_period == _TaxPeriod.year) {
        _anchorDate = DateTime(_anchorDate.year + delta, 1, 1);
      }
    });
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final maxAllowedDate = DateTime(now.year + 2, 12, 31);
    final firstDate = DateTime(2024, 1, 1);
    final rawInitial = _customRange ??
        DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: now,
        );
    final clampedStart = rawInitial.start.isBefore(firstDate) ? firstDate : rawInitial.start;
    final clampedEnd = rawInitial.end.isAfter(maxAllowedDate) ? maxAllowedDate : rawInitial.end;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: maxAllowedDate,
      initialDateRange: DateTimeRange(
        start: clampedStart,
        end: clampedEnd.isBefore(clampedStart) ? clampedStart : clampedEnd,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _period = _TaxPeriod.custom;
      });
    }
  }

  Future<void> _copyAmount(double amount, String label) async {
    final text = amount.toStringAsFixed(2).replaceAll('.', ',');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copié : $text €'),
        backgroundColor: AppTheme.emeraldGreen,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _exportCsv(String fileName, String content, String label) async {
    final ok = await downloadCsvFile(fileName, content);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Export "$label" téléchargé ($fileName)' : 'Export CSV indisponible sur cet appareil.'),
        backgroundColor: ok ? AppTheme.emeraldGreen : Colors.orangeAccent,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 760;

        return StreamBuilder<QuerySnapshot>(
          stream: _restaurantsStream,
          builder: (context, restoSnap) {
            final Map<String, RestaurantModel> restaurantsById = {};
            if (restoSnap.hasData) {
              for (final doc in restoSnap.data!.docs) {
                final data = Map<String, dynamic>.from(doc.data() as Map);
                data['id'] = doc.id;
                restaurantsById[doc.id] = RestaurantModel.fromJson(data);
              }
            }
            final sortedRestaurants = restaurantsById.values.toList()
              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

            return StreamBuilder<QuerySnapshot>(
              stream: _ordersStream,
              builder: (context, ordersSnap) {
                if (ordersSnap.hasError) {
                  return Center(
                    child: Text('Erreur Firestore : ${ordersSnap.error}', style: const TextStyle(color: Colors.redAccent)),
                  );
                }
                if (ordersSnap.connectionState == ConnectionState.waiting && !ordersSnap.hasData) {
                  return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                }

                final range = _activeRange();
                final allOrders = (ordersSnap.data?.docs ?? []).map((doc) => OrderModel.fromFirestore(doc)).toList();

                final filteredOrders = allOrders.where((o) {
                  if (range != null) {
                    final d = TaxDeclarationHelper.effectiveTaxDate(o);
                    if (d.isBefore(range.start) || d.isAfter(range.end)) return false;
                  }
                  if (_selectedRestaurantId != null && o.restaurantId != _selectedRestaurantId) {
                    return false;
                  }
                  return true;
                }).toList();

                final selectedResto = _selectedRestaurantId != null ? restaurantsById[_selectedRestaurantId] : null;
                final periodLabel = _periodLabel(range);
                final slug = _periodSlug();

                final PlatformTaxSummary? platformSummary = selectedResto == null
                    ? TaxDeclarationHelper.buildPlatformTaxSummary(
                        orders: filteredOrders,
                        restaurantsById: restaurantsById,
                        territory: _territory,
                        deliveryTaxMode: _deliveryTaxMode,
                        includeInProgress: _includeInProgress,
                      )
                    : null;

                final RestaurantTaxSummary? restoSummary = selectedResto != null
                    ? TaxDeclarationHelper.buildRestaurantTaxSummary(
                        restaurantId: selectedResto.id,
                        restaurantName: selectedResto.name,
                        orders: filteredOrders,
                        rule: selectedResto.feeShareRule,
                        territory: _territory,
                        regime: _inspectedRegime,
                        includeInProgress: _includeInProgress,
                        includeVersementLiberatoire: _includeVersementLiberatoire,
                        platformChargesVat: _platformChargesVat,
                      )
                    : null;

                return SingleChildScrollView(
                  padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(
                        isMobile: isMobile,
                        slug: slug,
                        periodLabel: periodLabel,
                        platformSummary: platformSummary,
                        restoSummary: restoSummary,
                      ),
                      const SizedBox(height: 16),
                      _buildFiltersCard(
                        isMobile: isMobile,
                        periodLabel: periodLabel,
                        sortedRestaurants: sortedRestaurants,
                        selectedResto: selectedResto,
                      ),
                      const SizedBox(height: 16),
                      if (platformSummary != null)
                        _buildPlatformBody(
                          isMobile: isMobile,
                          periodLabel: periodLabel,
                          summary: platformSummary,
                        )
                      else if (restoSummary != null)
                        _buildInspectedRestoBody(
                          isMobile: isMobile,
                          periodLabel: periodLabel,
                          restaurant: selectedResto!,
                          summary: restoSummary,
                        ),
                      const SizedBox(height: 20),
                      _buildDisclaimerFooter(),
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

  Widget _buildHeader({
    required bool isMobile,
    required String slug,
    required String periodLabel,
    required PlatformTaxSummary? platformSummary,
    required RestaurantTaxSummary? restoSummary,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.account_balance_outlined, color: AppTheme.emeraldGreen, size: 28),
                  const SizedBox(width: 10),
                  Text(
                    restoSummary == null
                        ? 'Assistant Taxes & Fiscalité (OpenFood)'
                        : 'Fiche Fiscale • ${restoSummary.restaurantName}',
                    style: TextStyle(
                      fontSize: isMobile ? 20 : 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                restoSummary == null
                    ? 'Préparation TVA (CA3) OpenFood, réconciliation Stripe & récapitulatif partenaires (DAC7) • $periodLabel'
                    : 'Aperçu exact des montants à déclarer côté restaurateur • $periodLabel',
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (restoSummary != null) ...[
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedRestaurantId = null),
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('Revenir à la vue Plateforme'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => _exportCsv(
                    'fiscalite_${restoSummary.restaurantId}_$slug.csv',
                    TaxDeclarationHelper.generateRestaurantTaxSummaryCsv(
                      summary: restoSummary,
                      periodLabel: periodLabel,
                      territory: _territory,
                      regime: _inspectedRegime,
                    ),
                    'Synthèse TVA',
                  ),
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Synthèse TVA CSV'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.emeraldGreen,
                    foregroundColor: Colors.white,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _exportCsv(
                    'journal_ventes_${restoSummary.restaurantId}_$slug.csv',
                    TaxDeclarationHelper.generateRestaurantOrdersJournalCsv(restoSummary),
                    'Journal Ventes',
                  ),
                  icon: const Icon(Icons.table_chart_outlined, size: 16),
                  label: const Text('Journal Ventes CSV'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.emeraldGreen,
                    side: const BorderSide(color: AppTheme.emeraldGreen),
                  ),
                ),
              ] else if (platformSummary != null) ...[
                ElevatedButton.icon(
                  onPressed: () => _exportCsv(
                    'openfood_ca3_$slug.csv',
                    TaxDeclarationHelper.generatePlatformTaxSummaryCsv(
                      summary: platformSummary,
                      periodLabel: periodLabel,
                      territory: _territory,
                      deliveryTaxMode: _deliveryTaxMode,
                    ),
                    'Synthèse CA3',
                  ),
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Synthèse CA3 CSV'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.emeraldGreen,
                    foregroundColor: Colors.white,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _exportCsv(
                    'openfood_dac7_restaurants_$slug.csv',
                    TaxDeclarationHelper.generatePlatformByRestaurantCsv(platformSummary),
                    'Par Restaurant (DAC7)',
                  ),
                  icon: const Icon(Icons.storefront, size: 16),
                  label: const Text('Par Restaurant CSV'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.emeraldGreen,
                    side: const BorderSide(color: AppTheme.emeraldGreen),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _exportCsv(
                    'openfood_journal_commandes_$slug.csv',
                    TaxDeclarationHelper.generatePlatformOrdersJournalCsv(platformSummary),
                    'Journal Commandes',
                  ),
                  icon: const Icon(Icons.receipt_long, size: 16),
                  label: const Text('Journal CSV'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white30),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFiltersCard({
    required bool isMobile,
    required String periodLabel,
    required List<RestaurantModel> sortedRestaurants,
    required RestaurantModel? selectedResto,
  }) {
    final validSelectedId = sortedRestaurants.any((r) => r.id == _selectedRestaurantId)
        ? _selectedRestaurantId
        : null;

    return GlassContainer(
      padding: EdgeInsets.all(isMobile ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _periodChip(_TaxPeriod.month, 'Mois'),
              _periodChip(_TaxPeriod.lastMonth, 'Mois dernier'),
              _periodChip(_TaxPeriod.quarter, 'Trimestre'),
              _periodChip(_TaxPeriod.lastQuarter, 'Trim. dernier'),
              _periodChip(_TaxPeriod.year, 'Année'),
              _periodChip(_TaxPeriod.all, 'Tout'),
              OutlinedButton.icon(
                onPressed: _pickCustomRange,
                icon: const Icon(Icons.date_range, size: 16, color: AppTheme.emeraldGreen),
                label: Text(
                  _period == _TaxPeriod.custom && _customRange != null
                      ? '${_fmtDate(_customRange!.start)} – ${_fmtDate(_customRange!.end)}'
                      : 'Plage personnalisée',
                  style: TextStyle(
                    color: _period == _TaxPeriod.custom ? AppTheme.emeraldGreen : Colors.white70,
                    fontSize: 12.5,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: _period == _TaxPeriod.custom ? AppTheme.emeraldGreen : Colors.white24,
                  ),
                ),
              ),
              if (_supportsAnchorStep)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.chevron_left, color: Colors.white70),
                        onPressed: () => _stepAnchor(-1),
                        tooltip: 'Période précédente',
                      ),
                      Text(
                        periodLabel,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.chevron_right, color: Colors.white70),
                        onPressed: () => _stepAnchor(1),
                        tooltip: 'Période suivante',
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: isMobile ? double.infinity : 300,
                child: DropdownButtonFormField<String?>(
                  initialValue: validSelectedId,
                  isExpanded: true,
                  dropdownColor: AppTheme.darkBackground,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: const InputDecoration(
                    labelText: 'Périmètre d\'analyse',
                    labelStyle: TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Vue Plateforme OpenFood (Global)', overflow: TextOverflow.ellipsis),
                    ),
                    ...sortedRestaurants.map(
                      (r) => DropdownMenuItem<String?>(
                        value: r.id,
                        child: Text('Restaurant : ${r.name}', overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (val) => setState(() => _selectedRestaurantId = val),
                ),
              ),
              SizedBox(
                width: isMobile ? double.infinity : 320,
                child: DropdownButtonFormField<TaxTerritory>(
                  initialValue: _territory,
                  isExpanded: true,
                  dropdownColor: AppTheme.darkBackground,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: const InputDecoration(
                    labelText: 'Territoire / Régime TVA',
                    labelStyle: TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                  ),
                  items: TaxTerritory.values
                      .map(
                        (t) => DropdownMenuItem<TaxTerritory>(
                          value: t,
                          child: Text(t.labelFr, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _territory = val);
                  },
                ),
              ),
              if (selectedResto == null)
                SizedBox(
                  width: isMobile ? double.infinity : 360,
                  child: DropdownButtonFormField<PlatformDeliveryTaxMode>(
                    initialValue: _deliveryTaxMode,
                    isExpanded: true,
                    dropdownColor: AppTheme.darkBackground,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: const InputDecoration(
                      labelText: 'Traitement comptable livraison',
                      labelStyle: TextStyle(color: Colors.white54),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                    items: PlatformDeliveryTaxMode.values
                        .map(
                          (m) => DropdownMenuItem<PlatformDeliveryTaxMode>(
                            value: m,
                            child: Text(m.labelFr, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _deliveryTaxMode = val);
                    },
                  ),
                )
              else
                SizedBox(
                  width: isMobile ? double.infinity : 340,
                  child: DropdownButtonFormField<RestaurantTaxRegime>(
                    initialValue: _inspectedRegime,
                    isExpanded: true,
                    dropdownColor: AppTheme.darkBackground,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: const InputDecoration(
                      labelText: 'Régime fiscal du restaurant',
                      labelStyle: TextStyle(color: Colors.white54),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                    items: RestaurantTaxRegime.values
                        .map(
                          (r) => DropdownMenuItem<RestaurantTaxRegime>(
                            value: r,
                            child: Text(r.labelFr, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _inspectedRegime = val);
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: _includeInProgress,
                    activeThumbColor: AppTheme.emeraldGreen,
                    activeTrackColor: AppTheme.emeraldGreen.withValues(alpha: 0.5),
                    onChanged: (val) => setState(() => _includeInProgress = val),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Inclure commandes en cours (statuts 1–2)',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
              if (selectedResto != null && _inspectedRegime.isMicro)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: _includeVersementLiberatoire,
                      activeThumbColor: AppTheme.emeraldGreen,
                      activeTrackColor: AppTheme.emeraldGreen.withValues(alpha: 0.5),
                      onChanged: (val) => setState(() => _includeVersementLiberatoire = val),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'Versement libératoire de l\'IR',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              if (selectedResto != null && _inspectedRegime.isVatLiable && !_territory.isVatExempt)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: _platformChargesVat,
                      activeThumbColor: AppTheme.emeraldGreen,
                      activeTrackColor: AppTheme.emeraldGreen.withValues(alpha: 0.5),
                      onChanged: (val) => setState(() => _platformChargesVat = val),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'OpenFood facture avec TVA (TVA déductible sur commission)',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _periodChip(_TaxPeriod period, String label) {
    final selected = _period == period;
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
      onSelected: (_) => setState(() => _period = period),
    );
  }

  Widget _buildPlatformBody({
    required bool isMobile,
    required String periodLabel,
    required PlatformTaxSummary summary,
  }) {
    final stdRate = _territory.isVatExempt ? 0.0 : _territory.standardVatRate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInfoBanner(
          icon: Icons.info_outline,
          color: Colors.lightBlueAccent,
          title: 'Principe fiscal OpenFood (Intermédiation / Mandat)',
          message:
              'Le volume total encaissé (${_fmtEuro(summary.totalGmvTtc)}) n\'est PAS le chiffre d\'affaires d\'OpenFood. '
              'Les parts reversées aux restaurants et aux livreurs sont des fonds de tiers hors CA. '
              'Seuls les commissions (${_fmtEuro(summary.totalCommissionTtc)}) et frais de service (${_fmtEuro(summary.totalServiceFeesTtc)})'
              '${_deliveryTaxMode == PlatformDeliveryTaxMode.platformResold ? " (+ livraison refacturée ${_fmtEuro(summary.includedDeliveryTtc)})" : ""} '
              'constituent le CA imposable d\'OpenFood.',
        ),
        const SizedBox(height: 16),
        _buildKpiGrid(
          isMobile: isMobile,
          cards: [
            _TaxKpiCardData(
              title: 'CA OpenFood à déclarer (HT)',
              value: _fmtEuro(summary.openFoodRevenueHt),
              subtitle: 'TTC : ${_fmtEuro(summary.openFoodRevenueTtc)} • Taux ${_fmtPct(stdRate)}',
              color: AppTheme.emeraldGreen,
              icon: Icons.business_center_outlined,
              copyValue: summary.openFoodRevenueHt,
              copyLabel: 'CA OpenFood HT',
            ),
            _TaxKpiCardData(
              title: 'TVA Collectée OpenFood (CA3)',
              value: _fmtEuro(summary.openFoodCollectedVat),
              subtitle: _territory.isVatExempt
                  ? 'Exonération / Franchise en base (${_territory.shortLabelFr})'
                  : 'Collectée au taux ${_fmtPct(stdRate)} sur commissions & service',
              color: Colors.lightBlueAccent,
              icon: Icons.receipt_outlined,
              copyValue: summary.openFoodCollectedVat,
              copyLabel: 'TVA Collectée OpenFood',
            ),
            _TaxKpiCardData(
              title: 'Fonds de tiers reversés (Hors CA)',
              value: _fmtEuro(summary.totalRestaurantTransfers + summary.totalDriverPayouts),
              subtitle:
                  'Restaurateurs : ${_fmtEuro(summary.totalRestaurantTransfers)} • Livreurs : ${_fmtEuro(summary.totalDriverPayouts)}',
              color: Colors.orangeAccent,
              icon: Icons.swap_horiz,
            ),
            _TaxKpiCardData(
              title: 'Volume encaissé (GMV Total)',
              value: _fmtEuro(summary.totalGmvTtc),
              subtitle:
                  '${summary.ordersCount} cmd (${summary.cancelledOrdersCount} annulées exclues) • Stripe est. ${_fmtEuro(summary.estimatedStripeFees)}',
              color: Colors.purpleAccent,
              icon: Icons.account_balance_wallet_outlined,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _subTabButton(
              selected: _platformSubTab == _AdminTaxSubTab.summaryAndGuide,
              label: 'Synthèse CA3 & Guide',
              icon: Icons.summarize_outlined,
              onTap: () => setState(() => _platformSubTab = _AdminTaxSubTab.summaryAndGuide),
            ),
            _subTabButton(
              selected: _platformSubTab == _AdminTaxSubTab.byRestaurant,
              label: 'Par Restaurant / DAC7 (${summary.restaurantSummaries.length})',
              icon: Icons.storefront,
              onTap: () => setState(() => _platformSubTab = _AdminTaxSubTab.byRestaurant),
            ),
            _subTabButton(
              selected: _platformSubTab == _AdminTaxSubTab.journal,
              label: 'Journal des commandes (${summary.ordersCount})',
              icon: Icons.list_alt,
              onTap: () => setState(() => _platformSubTab = _AdminTaxSubTab.journal),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_platformSubTab == _AdminTaxSubTab.summaryAndGuide)
          _buildPlatformSummaryAndGuide(summary, periodLabel, stdRate, isMobile)
        else if (_platformSubTab == _AdminTaxSubTab.byRestaurant)
          _buildPlatformByRestaurant(summary)
        else
          _buildPlatformOrdersJournal(summary),
      ],
    );
  }

  Widget _buildPlatformSummaryAndGuide(
    PlatformTaxSummary summary,
    String periodLabel,
    double stdRate,
    bool isMobile,
  ) {
    final reconciliationTotal = TaxDeclarationHelper.roundCurrency(
      summary.totalRestaurantTransfers +
          summary.totalDriverPayouts +
          summary.openFoodRevenueTtc,
    );
    final gap = TaxDeclarationHelper.roundCurrency(summary.totalGmvTtc - reconciliationTotal);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassContainer(
          padding: EdgeInsets.all(isMobile ? 14 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ventilation du Chiffre d\'Affaires OpenFood (à reporter sur la CA3)',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
                  columns: const [
                    DataColumn(label: Text('Source de revenus OpenFood', style: TextStyle(color: Colors.white70))),
                    DataColumn(label: Text('Taux TVA', style: TextStyle(color: Colors.white70))),
                    DataColumn(numeric: true, label: Text('Base HT (€)', style: TextStyle(color: AppTheme.emeraldGreen))),
                    DataColumn(numeric: true, label: Text('TVA Collectée (€)', style: TextStyle(color: Colors.lightBlueAccent))),
                    DataColumn(numeric: true, label: Text('Total TTC (€)', style: TextStyle(color: Colors.white))),
                  ],
                  rows: [
                    DataRow(cells: [
                      const DataCell(Text('Commissions sur ventes restaurants', style: TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtPct(stdRate), style: const TextStyle(color: Colors.white70))),
                      DataCell(Text(_fmtEuro(summary.totalCommissionHt), style: const TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtEuro(summary.totalCommissionVat), style: const TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtEuro(summary.totalCommissionTtc), style: const TextStyle(color: Colors.white))),
                    ]),
                    DataRow(cells: [
                      const DataCell(Text('Frais de service & petite commande clients', style: TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtPct(stdRate), style: const TextStyle(color: Colors.white70))),
                      DataCell(Text(_fmtEuro(summary.totalServiceFeesHt), style: const TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtEuro(summary.totalServiceFeesVat), style: const TextStyle(color: Colors.white))),
                      DataCell(Text(_fmtEuro(summary.totalServiceFeesTtc), style: const TextStyle(color: Colors.white))),
                    ]),
                    if (_deliveryTaxMode == PlatformDeliveryTaxMode.platformResold)
                      DataRow(cells: [
                        const DataCell(Text('Frais de livraison refacturés OpenFood', style: TextStyle(color: Colors.white))),
                        DataCell(Text(_fmtPct(stdRate), style: const TextStyle(color: Colors.white70))),
                        DataCell(Text(_fmtEuro(summary.includedDeliveryHt), style: const TextStyle(color: Colors.white))),
                        DataCell(Text(_fmtEuro(summary.includedDeliveryVat), style: const TextStyle(color: Colors.white))),
                        DataCell(Text(_fmtEuro(summary.includedDeliveryTtc), style: const TextStyle(color: Colors.white))),
                      ]),
                    DataRow(
                      color: WidgetStateProperty.all(AppTheme.emeraldGreen.withValues(alpha: 0.12)),
                      cells: [
                        const DataCell(Text('TOTAL CA OPENFOOD À DÉCLARER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                        DataCell(Text(_fmtPct(stdRate), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold))),
                        DataCell(
                          InkWell(
                            onTap: () => _copyAmount(summary.openFoodRevenueHt, 'Total CA OpenFood HT'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_fmtEuro(summary.openFoodRevenueHt), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold)),
                                const SizedBox(width: 4),
                                const Icon(Icons.copy, size: 13, color: AppTheme.emeraldGreen),
                              ],
                            ),
                          ),
                        ),
                        DataCell(
                          InkWell(
                            onTap: () => _copyAmount(summary.openFoodCollectedVat, 'Total TVA Collectée OpenFood'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_fmtEuro(summary.openFoodCollectedVat), style: const TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold)),
                                const SizedBox(width: 4),
                                const Icon(Icons.copy, size: 13, color: Colors.lightBlueAccent),
                              ],
                            ),
                          ),
                        ),
                        DataCell(Text(_fmtEuro(summary.openFoodRevenueTtc), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white12),
              const SizedBox(height: 12),
              const Text(
                'Réconciliation comptable des encaissements Stripe (Hors CA & Charges)',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 10),
              _reconciliationRow('Total encaissé clients (GMV TTC)', _fmtEuro(summary.totalGmvTtc), Colors.white),
              _reconciliationRow('• Dont viré directement aux restaurants (Stripe Connect)', '- ${_fmtEuro(summary.totalRestaurantTransfers)}', Colors.white70),
              _reconciliationRow('• Dont part livreurs (100 % livraison / dû)', '- ${_fmtEuro(summary.totalDriverPayouts)}', Colors.white70),
              if (gap.abs() > 0.05)
                _reconciliationRow('• Écart d\'arrondi / frais livraison non assignés', _fmtEuro(gap), Colors.amberAccent),
              _reconciliationRow('= Chiffre d\'affaires propre OpenFood (TTC)', _fmtEuro(summary.openFoodRevenueTtc), AppTheme.emeraldGreen),
              const SizedBox(height: 6),
              _reconciliationRow(
                'Frais bancaires Stripe estimés (~1,5 % + 0,25 € • Exonérés TVA Art. 261 C CGI)',
                '- ${_fmtEuro(summary.estimatedStripeFees)}',
                Colors.amberAccent,
              ),
              _reconciliationRow(
                'Marge OpenFood TTC estimée après frais Stripe',
                _fmtEuro(summary.openFoodNetAfterStripe),
                Colors.lightBlueAccent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassContainer(
          padding: EdgeInsets.all(isMobile ? 14 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.menu_book_outlined, color: AppTheme.emeraldGreen, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Guide pas-à-pas : Remplir la déclaration fiscale OpenFood',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _guideStep(
                step: '1',
                title: 'Déclarer uniquement les commissions & frais de service OpenFood (CA3 sur impots.gouv.fr)',
                description:
                    'Pour la période $periodLabel, déclarez en Opérations imposables (Ligne 01 / Ventes & prestations de services) '
                    'un chiffre d\'affaires HT de ${_fmtEuro(summary.openFoodRevenueHt)} — et non le GMV global de ${_fmtEuro(summary.totalGmvTtc)}.',
                copyAmount: summary.openFoodRevenueHt,
                copyLabel: 'CA OpenFood HT',
              ),
              _guideStep(
                step: '2',
                title: 'Reporter la TVA collectée au taux du territoire (${_fmtPct(stdRate)})',
                description: _territory.isVatExempt
                    ? 'Territoire configuré en exonération / franchise (0 % TVA). Aucune TVA à collecter sur cette période.'
                    : 'Indiquez ${_fmtEuro(summary.openFoodCollectedVat)} en TVA collectée (base ${_fmtEuro(summary.openFoodRevenueHt)} HT à ${_fmtPct(stdRate)}). '
                        'Pensez à déduire séparément la TVA figurant sur vos factures fournisseurs (hébergement OVH, logiciels, comptable) dans "TVA déductible sur biens et services". '
                        'Attention : les frais Stripe (${_fmtEuro(summary.estimatedStripeFees)}) sont des frais financiers exonérés de TVA (0 € de TVA déductible).',
                copyAmount: _territory.isVatExempt ? null : summary.openFoodCollectedVat,
                copyLabel: 'TVA Collectée',
              ),
              _guideStep(
                step: '3',
                title: 'Facturation mensuelle & Déclaration annuelle plateformes (DAC7)',
                description:
                    'Émettez mensuellement pour chaque restaurant partenaire une facture récapitulative des commissions (${_fmtEuro(summary.totalCommissionTtc)} au total sur la période) '
                    'afin qu\'il puisse déduire cette charge et la TVA associée. Exportez l\'onglet "Par Restaurant / DAC7" en CSV pour vos obligations annuelles d\'opérateur de plateforme.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlatformByRestaurant(PlatformTaxSummary summary) {
    if (summary.restaurantSummaries.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('Aucune commande éligible sur cette période.', style: TextStyle(color: Colors.white54)),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
          columns: const [
            DataColumn(label: Text('Restaurant', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('Cmd', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('CA Plats TTC', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('Base HT Resto', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('TVA Resto', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('Comm. OpenFood TTC', style: TextStyle(color: AppTheme.emeraldGreen))),
            DataColumn(numeric: true, label: Text('Net Stripe Resto', style: TextStyle(color: Colors.lightBlueAccent))),
            DataColumn(label: Text('Action', style: TextStyle(color: Colors.white70))),
          ],
          rows: summary.restaurantSummaries.map((r) {
            return DataRow(
              cells: [
                DataCell(Text(r.restaurantName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                DataCell(Text('${r.ordersCount}', style: const TextStyle(color: Colors.white70))),
                DataCell(Text(_fmtEuro(r.foodNetTtc), style: const TextStyle(color: Colors.white))),
                DataCell(Text(_fmtEuro(r.taxableSalesHt), style: const TextStyle(color: Colors.white70))),
                DataCell(Text(_fmtEuro(r.collectedVatTotal), style: const TextStyle(color: Colors.white70))),
                DataCell(Text(_fmtEuro(r.commissionTtc), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold))),
                DataCell(Text(_fmtEuro(r.netTransferredStripe), style: const TextStyle(color: Colors.lightBlueAccent))),
                DataCell(
                  TextButton.icon(
                    onPressed: () => setState(() => _selectedRestaurantId = r.restaurantId),
                    icon: const Icon(Icons.visibility_outlined, size: 16, color: AppTheme.emeraldGreen),
                    label: const Text('Voir fiche', style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 12.5)),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildPlatformOrdersJournal(PlatformTaxSummary summary) {
    if (summary.orderLines.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('Aucune commande sur cette période.', style: TextStyle(color: Colors.white54)),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary.orderLines.length > 200)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Affichage limité aux 200 commandes les plus récentes sur ${summary.orderLines.length} (exportez le CSV pour l\'intégralité).',
                style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
              columns: const [
                DataColumn(label: Text('Date', style: TextStyle(color: Colors.white70))),
                DataColumn(label: Text('N° Cmd', style: TextStyle(color: Colors.white70))),
                DataColumn(label: Text('Restaurant', style: TextStyle(color: Colors.white70))),
                DataColumn(numeric: true, label: Text('Client TTC', style: TextStyle(color: Colors.white))),
                DataColumn(numeric: true, label: Text('Plats Net', style: TextStyle(color: Colors.white70))),
                DataColumn(numeric: true, label: Text('Comm. OpenFood', style: TextStyle(color: AppTheme.emeraldGreen))),
                DataColumn(numeric: true, label: Text('Service', style: TextStyle(color: Colors.lightBlueAccent))),
                DataColumn(numeric: true, label: Text('Livraison / Livreur', style: TextStyle(color: Colors.orangeAccent))),
                DataColumn(numeric: true, label: Text('Net Resto', style: TextStyle(color: Colors.white))),
              ],
              rows: summary.orderLines.take(200).map((line) {
                final shortId = line.order.id.length > 6
                    ? line.order.id.substring(0, 6).toUpperCase()
                    : line.order.id.toUpperCase();
                return DataRow(cells: [
                  DataCell(Text(_fmtDateTime(line.effectiveDate), style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  DataCell(Text('#$shortId', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                  DataCell(Text(line.order.restaurantName, style: const TextStyle(color: Colors.white))),
                  DataCell(Text(_fmtEuro(line.order.totalAmount), style: const TextStyle(color: Colors.white))),
                  DataCell(Text(_fmtEuro(line.foodNetTtc), style: const TextStyle(color: Colors.white70))),
                  DataCell(Text(_fmtEuro(line.commissionTtc), style: const TextStyle(color: AppTheme.emeraldGreen))),
                  DataCell(Text(_fmtEuro(line.platformServiceFeesTtc), style: const TextStyle(color: Colors.lightBlueAccent))),
                  DataCell(Text(_fmtEuro(line.driverPayout > 0 ? line.driverPayout : line.deliveryFeeTtc), style: const TextStyle(color: Colors.orangeAccent))),
                  DataCell(Text(_fmtEuro(line.restaurantTransferAmount), style: const TextStyle(color: Colors.white))),
                ]);
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInspectedRestoBody({
    required bool isMobile,
    required String periodLabel,
    required RestaurantModel restaurant,
    required RestaurantTaxSummary summary,
  }) {
    final bool vatActive = _inspectedRegime.isVatLiable && !_territory.isVatExempt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInfoBanner(
          icon: Icons.lightbulb_outline,
          color: AppTheme.emeraldGreen,
          title: 'Règle fiscale Restaurateur : 100 % du prix des plats à déclarer (avant commission)',
          message:
              'Le restaurant doit déclarer l\'intégralité de ses ventes plats nettes de remises (${_fmtEuro(summary.taxableSalesTtc)} TTC), '
              'et non uniquement le virement Stripe reçu (${_fmtEuro(summary.netTransferredStripe)}). '
              'La commission OpenFood (${_fmtEuro(summary.commissionTtc)}) constitue une charge professionnelle déductible.\n'
              'Règle active : ${RestaurantFeeShareHelper.describeRuleFr(restaurant.feeShareRule)}',
        ),
        const SizedBox(height: 16),
        _buildKpiGrid(
          isMobile: isMobile,
          cards: [
            _TaxKpiCardData(
              title: 'CA Brut Plats à déclarer (TTC)',
              value: _fmtEuro(summary.taxableSalesTtc),
              subtitle: vatActive
                  ? 'Base HT : ${_fmtEuro(summary.taxableSalesHt)} • ${summary.ordersCount} commandes'
                  : '${summary.ordersCount} commandes (${summary.cancelledOrdersCount} annulées exclues)',
              color: AppTheme.emeraldGreen,
              icon: Icons.store_mall_directory_outlined,
              copyValue: vatActive ? summary.taxableSalesHt : summary.taxableSalesTtc,
              copyLabel: vatActive ? 'Base HT à déclarer' : 'CA à déclarer',
            ),
            _TaxKpiCardData(
              title: vatActive ? 'TVA Collectée sur ventes' : 'Franchise / Exonération TVA',
              value: vatActive ? _fmtEuro(summary.collectedVatTotal) : '0,00 €',
              subtitle: vatActive
                  ? 'Ventilée sur ${summary.vatBreakdown.length} taux'
                  : 'Aucune TVA facturée ni collectée',
              color: Colors.lightBlueAccent,
              icon: Icons.percent,
              copyValue: vatActive ? summary.collectedVatTotal : null,
              copyLabel: 'TVA Collectée',
            ),
            if (_inspectedRegime.isMicro)
              _TaxKpiCardData(
                title: 'Cotisations URSSAF estimées',
                value: _fmtEuro(summary.estimatedUrssaf),
                subtitle: 'Taux ${_fmtPct(_inspectedRegime.urssafRatePercent)}'
                    '${summary.estimatedVersementLiberatoire > 0 ? " + IR ${_fmtEuro(summary.estimatedVersementLiberatoire)}" : ""}',
                color: Colors.orangeAccent,
                icon: Icons.account_balance,
                copyValue: summary.taxableSalesTtc,
                copyLabel: 'CA Micro-entreprise',
              )
            else
              _TaxKpiCardData(
                title: 'TVA Déductible (Comm. OpenFood)',
                value: vatActive ? _fmtEuro(summary.deductibleCommissionVat) : '0,00 €',
                subtitle: 'Commission TTC : ${_fmtEuro(summary.commissionTtc)} (HT ${_fmtEuro(summary.commissionHt)})',
                color: Colors.orangeAccent,
                icon: Icons.receipt_long_outlined,
                copyValue: vatActive ? summary.deductibleCommissionVat : null,
                copyLabel: 'TVA Déductible OpenFood',
              ),
            _TaxKpiCardData(
              title: _inspectedRegime.isMicro
                  ? 'Total Micro-social & IR estimé'
                  : (summary.netVatDue < 0 ? 'Crédit de TVA estimé' : 'Solde TVA nette estimé'),
              value: _inspectedRegime.isMicro
                  ? _fmtEuro(summary.totalEstimatedMicroTaxes)
                  : _fmtEuro(summary.netVatDue.abs()),
              subtitle: 'Net viré Stripe au restaurant : ${_fmtEuro(summary.netTransferredStripe)}',
              color: summary.netVatDue < 0 ? Colors.tealAccent : Colors.purpleAccent,
              icon: Icons.calculate_outlined,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _subTabButton(
              selected: _restoSubTab == _RestoSubTab.vatAndCharges,
              label: 'À déclarer & TVA',
              icon: Icons.calculate_outlined,
              onTap: () => setState(() => _restoSubTab = _RestoSubTab.vatAndCharges),
            ),
            _subTabButton(
              selected: _restoSubTab == _RestoSubTab.guide,
              label: 'Guide pas-à-pas',
              icon: Icons.menu_book_outlined,
              onTap: () => setState(() => _restoSubTab = _RestoSubTab.guide),
            ),
            _subTabButton(
              selected: _restoSubTab == _RestoSubTab.journal,
              label: 'Journal des ventes (${summary.ordersCount})',
              icon: Icons.list_alt,
              onTap: () => setState(() => _restoSubTab = _RestoSubTab.journal),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_restoSubTab == _RestoSubTab.vatAndCharges)
          _buildRestoVatBreakdown(summary, vatActive, isMobile)
        else if (_restoSubTab == _RestoSubTab.guide)
          _buildRestoGuide(summary, periodLabel, vatActive, isMobile)
        else
          _buildRestoJournal(summary),
      ],
    );
  }

  Widget _buildRestoVatBreakdown(RestaurantTaxSummary summary, bool vatActive, bool isMobile) {
    return GlassContainer(
      padding: EdgeInsets.all(isMobile ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ventilation du Chiffre d\'Affaires par taux de TVA',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 12),
          if (summary.vatBreakdown.isEmpty)
            const Text('Aucune vente enregistrée sur la période.', style: TextStyle(color: Colors.white54))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
                columns: const [
                  DataColumn(label: Text('Taux TVA', style: TextStyle(color: Colors.white70))),
                  DataColumn(numeric: true, label: Text('Articles', style: TextStyle(color: Colors.white70))),
                  DataColumn(numeric: true, label: Text('Base HT à reporter (€)', style: TextStyle(color: AppTheme.emeraldGreen))),
                  DataColumn(numeric: true, label: Text('TVA Collectée (€)', style: TextStyle(color: Colors.lightBlueAccent))),
                  DataColumn(numeric: true, label: Text('Total TTC (€)', style: TextStyle(color: Colors.white))),
                ],
                rows: [
                  ...summary.vatBreakdown.map(
                    (row) => DataRow(cells: [
                      DataCell(Text(_fmtPct(row.vatRate), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                      DataCell(Text('${row.itemsCount}', style: const TextStyle(color: Colors.white70))),
                      DataCell(
                        InkWell(
                          onTap: () => _copyAmount(row.baseHt, 'Base HT (${_fmtPct(row.vatRate)})'),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_fmtEuro(row.baseHt), style: const TextStyle(color: AppTheme.emeraldGreen)),
                              const SizedBox(width: 4),
                              const Icon(Icons.copy, size: 12, color: AppTheme.emeraldGreen),
                            ],
                          ),
                        ),
                      ),
                      DataCell(
                        InkWell(
                          onTap: () => _copyAmount(row.vatAmount, 'TVA (${_fmtPct(row.vatRate)})'),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_fmtEuro(row.vatAmount), style: const TextStyle(color: Colors.lightBlueAccent)),
                              const SizedBox(width: 4),
                              const Icon(Icons.copy, size: 12, color: Colors.lightBlueAccent),
                            ],
                          ),
                        ),
                      ),
                      DataCell(Text(_fmtEuro(row.totalTtc), style: const TextStyle(color: Colors.white))),
                    ]),
                  ),
                  DataRow(
                    color: WidgetStateProperty.all(AppTheme.emeraldGreen.withValues(alpha: 0.12)),
                    cells: [
                      const DataCell(Text('TOTAL VENTES', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                      const DataCell(Text('—', style: TextStyle(color: Colors.white54))),
                      DataCell(Text(_fmtEuro(summary.taxableSalesHt), style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold))),
                      DataCell(Text(_fmtEuro(summary.collectedVatTotal), style: const TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.bold))),
                      DataCell(Text(_fmtEuro(summary.taxableSalesTtc), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          const Divider(color: Colors.white12),
          const SizedBox(height: 10),
          _reconciliationRow('Ventes brutes plats TTC', _fmtEuro(summary.foodGrossTtc), Colors.white),
          if (summary.discountTotal > 0)
            _reconciliationRow('Remises codes promo déduites', '- ${_fmtEuro(summary.discountTotal)}', Colors.amberAccent),
          if (summary.restaurantDeliveryTtc > 0)
            _reconciliationRow('Frais de livraison reversés au restaurant', '+ ${_fmtEuro(summary.restaurantDeliveryTtc)}', Colors.white70),
          _reconciliationRow('Commission OpenFood TTC (charge déductible)', '- ${_fmtEuro(summary.commissionTtc)}', Colors.orangeAccent),
          if (vatActive)
            _reconciliationRow(
              'Dont TVA déductible sur commission OpenFood',
              _fmtEuro(summary.deductibleCommissionVat),
              Colors.lightBlueAccent,
            ),
          _reconciliationRow('Net viré sur compte Stripe restaurant', _fmtEuro(summary.netTransferredStripe), AppTheme.emeraldGreen),
        ],
      ),
    );
  }

  Widget _buildRestoGuide(RestaurantTaxSummary summary, String periodLabel, bool vatActive, bool isMobile) {
    return GlassContainer(
      padding: EdgeInsets.all(isMobile ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Guide de déclaration • ${_inspectedRegime.labelFr}',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 12),
          if (_inspectedRegime.isMicro) ...[
            _guideStep(
              step: '1',
              title: 'Déclarer le CA encaissé sur autoentrepreneur.urssaf.fr',
              description:
                  'Reportez le chiffre d\'affaires brut avant commission OpenFood pour $periodLabel : ${_fmtEuro(summary.taxableSalesTtc)}.',
              copyAmount: summary.taxableSalesTtc,
              copyLabel: 'CA Micro-entreprise',
            ),
            _guideStep(
              step: '2',
              title: 'Estimation des cotisations sociales & impôt',
              description:
                  'Cotisations URSSAF (${_fmtPct(_inspectedRegime.urssafRatePercent)}) : ${_fmtEuro(summary.estimatedUrssaf)}'
                  '${summary.estimatedVersementLiberatoire > 0 ? " + Versement libératoire IR : ${_fmtEuro(summary.estimatedVersementLiberatoire)}" : ""}.',
              copyAmount: summary.totalEstimatedMicroTaxes,
              copyLabel: 'Total URSSAF estimé',
            ),
          ] else if (!vatActive) ...[
            _guideStep(
              step: '1',
              title: 'Franchise en base / Exonération de TVA',
              description:
                  'Aucune TVA n\'est à déclarer ni à reverser (Art. 293 B du CGI ou territoire exonéré). '
                  'Le chiffre d\'affaires de référence à retenir en comptabilité pour $periodLabel est de ${_fmtEuro(summary.taxableSalesTtc)}.',
              copyAmount: summary.taxableSalesTtc,
              copyLabel: 'CA période',
            ),
            _guideStep(
              step: '2',
              title: 'Comptabiliser la commission OpenFood en charge',
              description:
                  'Enregistrez les factures OpenFood (${_fmtEuro(summary.commissionTtc)} TTC) en prestations / commissions externes.',
            ),
          ] else ...[
            _guideStep(
              step: '1',
              title: 'Reporter le CA HT sur la déclaration CA3 / CA12 (impots.gouv.fr)',
              description:
                  'Ventilez vos bases HT par taux (${summary.vatBreakdown.map((r) => "${_fmtPct(r.vatRate)} : ${_fmtEuro(r.baseHt)}").join(" • ")}) '
                  'pour un total imposable de ${_fmtEuro(summary.taxableSalesHt)} HT.',
              copyAmount: summary.taxableSalesHt,
              copyLabel: 'Total CA HT',
            ),
            _guideStep(
              step: '2',
              title: 'TVA collectée et TVA déductible sur commission OpenFood',
              description:
                  'TVA brute collectée sur ventes : ${_fmtEuro(summary.collectedVatTotal)}. '
                  'TVA déductible sur facture commission OpenFood : ${_fmtEuro(summary.deductibleCommissionVat)}. '
                  'Solde net estimé : ${_fmtEuro(summary.netVatDue.abs())} ${summary.netVatDue < 0 ? "(crédit de TVA)" : "(à reverser)"}.',
              copyAmount: summary.collectedVatTotal,
              copyLabel: 'TVA Collectée',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRestoJournal(RestaurantTaxSummary summary) {
    if (summary.orderLines.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('Aucune commande pour ce restaurant sur la période.', style: TextStyle(color: Colors.white54)),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.05)),
          columns: const [
            DataColumn(label: Text('Date', style: TextStyle(color: Colors.white70))),
            DataColumn(label: Text('N° Cmd', style: TextStyle(color: Colors.white70))),
            DataColumn(numeric: true, label: Text('Plats Net TTC', style: TextStyle(color: Colors.white))),
            DataColumn(numeric: true, label: Text('Base HT', style: TextStyle(color: AppTheme.emeraldGreen))),
            DataColumn(numeric: true, label: Text('TVA', style: TextStyle(color: Colors.lightBlueAccent))),
            DataColumn(numeric: true, label: Text('Comm. OpenFood', style: TextStyle(color: Colors.orangeAccent))),
            DataColumn(numeric: true, label: Text('Net Stripe', style: TextStyle(color: Colors.white))),
          ],
          rows: summary.orderLines.take(200).map((line) {
            final shortId = line.order.id.length > 6
                ? line.order.id.substring(0, 6).toUpperCase()
                : line.order.id.toUpperCase();
            return DataRow(cells: [
              DataCell(Text(_fmtDateTime(line.effectiveDate), style: const TextStyle(color: Colors.white70, fontSize: 12))),
              DataCell(Text('#$shortId', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
              DataCell(Text(_fmtEuro(line.foodNetTtc), style: const TextStyle(color: Colors.white))),
              DataCell(Text(_fmtEuro(line.foodNetHt), style: const TextStyle(color: AppTheme.emeraldGreen))),
              DataCell(Text(_fmtEuro(line.foodVatAmount), style: const TextStyle(color: Colors.lightBlueAccent))),
              DataCell(Text(_fmtEuro(line.commissionTtc), style: const TextStyle(color: Colors.orangeAccent))),
              DataCell(Text(_fmtEuro(line.restaurantTransferAmount), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
            ]);
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildInfoBanner({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 4),
                Text(message, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid({required bool isMobile, required List<_TaxKpiCardData> cards}) {
    if (isMobile) {
      return Column(
        children: cards
            .map((c) => Padding(padding: const EdgeInsets.only(bottom: 10), child: _buildKpiCard(c)))
            .toList(),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: cards
          .map(
            (c) => Expanded(
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: _buildKpiCard(c)),
            ),
          )
          .toList(),
    );
  }

  Widget _buildKpiCard(_TaxKpiCardData card) {
    return GlassContainer(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(card.icon, color: card.color, size: 22),
              if (card.copyValue != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Copier ${card.copyLabel ?? ""}',
                  icon: const Icon(Icons.copy, size: 15, color: Colors.white54),
                  onPressed: () => _copyAmount(card.copyValue!, card.copyLabel ?? card.title),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(card.title, style: const TextStyle(color: Colors.white60, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            card.value,
            style: TextStyle(color: card.color, fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(card.subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
        ],
      ),
    );
  }

  Widget _subTabButton({
    required bool selected,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: selected ? AppTheme.emeraldGreen : Colors.white60),
      label: Text(label),
      selected: selected,
      selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 13,
      ),
      side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white24),
      onSelected: (_) => onTap(),
    );
  }

  Widget _reconciliationRow(String label, String amount, Color amountColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13))),
          Text(amount, style: TextStyle(color: amountColor, fontWeight: FontWeight.bold, fontSize: 13.5)),
        ],
      ),
    );
  }

  Widget _guideStep({
    required String step,
    required String title,
    required String description,
    double? copyAmount,
    String? copyLabel,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: AppTheme.emeraldGreen.withValues(alpha: 0.2),
            child: Text(step, style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 4),
                Text(description, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              ],
            ),
          ),
          if (copyAmount != null)
            IconButton(
              icon: const Icon(Icons.copy, size: 16, color: AppTheme.emeraldGreen),
              tooltip: 'Copier ${copyLabel ?? ""}',
              onPressed: () => _copyAmount(copyAmount, copyLabel ?? title),
            ),
        ],
      ),
    );
  }

  Widget _buildDisclaimerFooter() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: const Text(
        'Aide préparatoire basée sur les commandes enregistrées dans OpenFood et les taux de TVA configurés sur les produits. '
        'Ces estimations ne se substituent pas à la validation de votre expert-comptable ou de l\'administration fiscale.',
        style: TextStyle(color: Colors.white54, fontSize: 11.5),
      ),
    );
  }
}

class _TaxKpiCardData {
  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final IconData icon;
  final double? copyValue;
  final String? copyLabel;

  const _TaxKpiCardData({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
    this.copyValue,
    this.copyLabel,
  });
}
