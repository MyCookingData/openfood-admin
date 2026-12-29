import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';
import 'package:openfood_models/openfood_models.dart';
import 'carousel_dialog.dart';

enum _BannerKpiPeriod { days7, days30, all }

class CarouselTab extends StatefulWidget {
  const CarouselTab({super.key});

  @override
  State<CarouselTab> createState() => _CarouselTabState();
}

class _CarouselTabState extends State<CarouselTab> {
  late final Stream<QuerySnapshot> _carouselsStream;
  late final Stream<QuerySnapshot> _bannerEventsStream;
  late final Stream<QuerySnapshot> _restaurantsStream;
  _BannerKpiPeriod _period = _BannerKpiPeriod.days30;

  @override
  void initState() {
    super.initState();
    _carouselsStream = FirebaseFirestore.instance
        .collection('carousels')
        .orderBy('sortOrder', descending: false)
        .snapshots();
    _bannerEventsStream = FirebaseFirestore.instance
        .collection('analytics_events')
        .where('eventType', isEqualTo: BannerAnalyticsEventTypes.eventType)
        .snapshots();
    _restaurantsStream =
        FirebaseFirestore.instance.collection('restaurants').snapshots();
  }

  (DateTime?, DateTime?) _resolveDateRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      _BannerKpiPeriod.days7 => (today.subtract(const Duration(days: 6)), today),
      _BannerKpiPeriod.days30 => (today.subtract(const Duration(days: 29)), today),
      _BannerKpiPeriod.all => (null, null),
    };
  }

  void _showAddCarouselDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const CarouselDialog(),
    );
  }

  void _showEditCarouselDialog(BuildContext context, CarouselModel carousel) {
    showDialog(
      context: context,
      builder: (context) => CarouselDialog(carousel: carousel),
    );
  }

  Future<void> _deleteCarousel(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Confirmer la suppression', style: TextStyle(color: Colors.white)),
        content: const Text('Voulez-vous vraiment supprimer cette bannière ?', style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await FirebaseFirestore.instance.collection('carousels').doc(id).delete();
    }
  }

  Future<void> _onReorder(int oldIndex, int newIndex, List<CarouselModel> carousels) async {
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }

    final item = carousels.removeAt(oldIndex);
    carousels.insert(newIndex, item);

    final batch = FirebaseFirestore.instance.batch();
    for (int i = 0; i < carousels.length; i++) {
      final docRef = FirebaseFirestore.instance.collection('carousels').doc(carousels[i].id);
      batch.update(docRef, {'sortOrder': i});
    }
    await batch.commit();
  }

  Widget _periodChip(_BannerKpiPeriod value, String label) {
    final selected = _period == value;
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
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _period = value),
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) {
    return GlassContainer(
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
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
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

  @override
  Widget build(BuildContext context) {
    final (startDate, endDate) = _resolveDateRange();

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
                    'Bannières Accueil',
                    style: TextStyle(
                      fontSize: isMobile ? 22 : 32,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _periodChip(_BannerKpiPeriod.days7, '7 j'),
                      _periodChip(_BannerKpiPeriod.days30, '30 j'),
                      _periodChip(_BannerKpiPeriod.all, 'Tout'),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () => _showAddCarouselDialog(context),
                        icon: const Icon(Icons.add, size: 18),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
                        ),
                        label: Text(isMobile ? 'Nouvelle' : 'Nouvelle Bannière'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: _carouselsStream,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent));
                    }
                    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                    }

                    final carousels = (snapshot.data?.docs ?? const [])
                        .map((doc) => CarouselModel.fromFirestore(doc))
                        .toList();

                    return StreamBuilder<QuerySnapshot>(
                      stream: _bannerEventsStream,
                      builder: (context, evSnap) {
                        final events = (evSnap.data?.docs ?? const []).map((doc) {
                          final data = Map<String, dynamic>.from(doc.data() as Map);
                          data['id'] = doc.id;
                          return AnalyticsEvent.fromJson(data);
                        }).toList();

                        return StreamBuilder<QuerySnapshot>(
                          stream: _restaurantsStream,
                          builder: (context, restoSnap) {
                            final Map<String, String> restoNamesById = {};
                            for (final d in restoSnap.data?.docs ?? const []) {
                              final m = d.data() as Map<String, dynamic>;
                              final n = (m['name'] ?? '').toString().trim();
                              if (n.isNotEmpty) {
                                restoNamesById[d.id] = n;
                              }
                            }

                            final summary = BannerAnalyticsHelper.aggregate(
                              banners: carousels,
                              events: events,
                              startDate: startDate,
                              endDate: endDate,
                            );
                            final metricsById = summary.byBannerId;
                            final ctrText =
                                '${summary.ctrPercent.toStringAsFixed(1).replaceAll('.', ',')} %';

                            final kpiCards = [
                              _kpiCard(
                                'Vues (Impressions)',
                                '${summary.totalImpressions}',
                                Icons.visibility_outlined,
                                Colors.lightBlueAccent,
                              ),
                              _kpiCard(
                                'Clics clients',
                                '${summary.totalClicks}',
                                Icons.touch_app_outlined,
                                AppTheme.emeraldGreen,
                              ),
                              _kpiCard(
                                'Taux de clic (CTR)',
                                ctrText,
                                Icons.percent_rounded,
                                Colors.amberAccent,
                              ),
                              _kpiCard(
                                'Clients uniques',
                                '${summary.uniqueClickers} clics • ${summary.uniqueViewers} vues',
                                Icons.people_outline,
                                Colors.purpleAccent,
                              ),
                            ];

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (isMobile)
                                  Column(
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: kpiCards[0]),
                                          const SizedBox(width: 8),
                                          Expanded(child: kpiCards[1]),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(child: kpiCards[2]),
                                          const SizedBox(width: 8),
                                          Expanded(child: kpiCards[3]),
                                        ],
                                      ),
                                    ],
                                  )
                                else
                                  Row(
                                    children: kpiCards
                                        .map((c) => Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                                child: c,
                                              ),
                                            ))
                                        .toList(),
                                  ),
                                const SizedBox(height: 14),
                                Expanded(
                                  child: carousels.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'Aucune bannière trouvée.',
                                            style: TextStyle(color: Colors.white70, fontSize: 18),
                                          ),
                                        )
                                      : ReorderableListView.builder(
                                          onReorder: (oldIndex, newIndex) =>
                                              _onReorder(oldIndex, newIndex, List.from(carousels)),
                                          itemCount: carousels.length,
                                          itemBuilder: (context, index) {
                                            final carousel = carousels[index];
                                            final status = carousel.scheduleStatus();
                                            final dateRangeLabel = carousel.formattedDateRangeFr();
                                            final metrics = metricsById[carousel.id];
                                            final linkedRestoId =
                                                BannerAnalyticsHelper.resolveBannerRestaurantId(carousel);
                                            final linkedRestoName = linkedRestoId != null
                                                ? (restoNamesById[linkedRestoId] ?? linkedRestoId)
                                                : null;

                                            final Color borderColor;
                                            switch (status) {
                                              case CarouselScheduleStatus.active:
                                                borderColor = AppTheme.emeraldGreen.withValues(alpha: 0.5);
                                                break;
                                              case CarouselScheduleStatus.scheduled:
                                                borderColor = Colors.lightBlueAccent.withValues(alpha: 0.65);
                                                break;
                                              case CarouselScheduleStatus.expired:
                                                borderColor = Colors.orangeAccent.withValues(alpha: 0.65);
                                                break;
                                              case CarouselScheduleStatus.inactive:
                                                borderColor = Colors.redAccent.withValues(alpha: 0.5);
                                                break;
                                            }

                                            Widget buildStatusBadge(String label, Color color) {
                                              return Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: color.withValues(alpha: 0.85),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  label,
                                                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                                                ),
                                              );
                                            }

                                            return Card(
                                              key: ValueKey(carousel.id),
                                              color: AppTheme.lighterDarkBackground,
                                              margin: const EdgeInsets.only(bottom: 12),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                                side: BorderSide(color: borderColor),
                                              ),
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(12),
                                                  image: carousel.imageUrl != null && carousel.imageUrl!.isNotEmpty
                                                      ? DecorationImage(
                                                          image: NetworkImage(carousel.imageUrl!),
                                                          fit: BoxFit.cover,
                                                          colorFilter: ColorFilter.mode(
                                                            Colors.black.withValues(alpha: 0.65),
                                                            BlendMode.darken,
                                                          ),
                                                        )
                                                      : null,
                                                  gradient: (carousel.imageUrl == null || carousel.imageUrl!.isEmpty) &&
                                                          carousel.gradientColorsHex.isNotEmpty
                                                      ? LinearGradient(
                                                          colors: carousel.gradientColorsHex
                                                              .map((c) => Color(int.parse(c.replaceAll('#', '0xFF'))))
                                                              .toList(),
                                                        )
                                                      : null,
                                                ),
                                                child: ListTile(
                                                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                                  leading: carousel.logoUrl != null && carousel.logoUrl!.isNotEmpty
                                                      ? ClipRRect(
                                                          borderRadius: BorderRadius.circular(8),
                                                          child: Image.network(carousel.logoUrl!, width: 40, height: 40, fit: BoxFit.cover),
                                                        )
                                                      : Text(
                                                          carousel.emoji,
                                                          style: const TextStyle(fontSize: 40),
                                                        ),
                                                  title: Wrap(
                                                    spacing: 8,
                                                    runSpacing: 6,
                                                    crossAxisAlignment: WrapCrossAlignment.center,
                                                    children: [
                                                      Text(
                                                        carousel.title,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 18,
                                                          shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                                        ),
                                                      ),
                                                      buildStatusBadge(
                                                        carousel.placement == CarouselPlacement.home
                                                            ? 'Accueil'
                                                            : 'Fiche Resto',
                                                        carousel.placement == CarouselPlacement.home
                                                            ? Colors.blueGrey.shade700
                                                            : Colors.teal.shade700,
                                                      ),
                                                      if (linkedRestoName != null)
                                                        buildStatusBadge(
                                                          linkedRestoName,
                                                          Colors.indigo.shade600,
                                                        ),
                                                      if (status == CarouselScheduleStatus.inactive)
                                                        buildStatusBadge('Inactif', Colors.redAccent)
                                                      else if (status == CarouselScheduleStatus.scheduled)
                                                        buildStatusBadge('Programmé', Colors.lightBlueAccent.shade700)
                                                      else if (status == CarouselScheduleStatus.expired)
                                                        buildStatusBadge('Expiré', Colors.orange.shade800)
                                                      else if (dateRangeLabel != null)
                                                        buildStatusBadge('En cours', AppTheme.emeraldGreen),
                                                      if (carousel.isSponsored)
                                                        buildStatusBadge('Sponsorisé', Colors.amber.shade800),
                                                    ],
                                                  ),
                                                  subtitle: Padding(
                                                    padding: const EdgeInsets.only(top: 8.0),
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          carousel.subtitle,
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                                          ),
                                                        ),
                                                        const SizedBox(height: 8),
                                                        Container(
                                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                          decoration: BoxDecoration(
                                                            color: Colors.black.withValues(alpha: 0.55),
                                                            borderRadius: BorderRadius.circular(8),
                                                            border: Border.all(color: Colors.white24),
                                                          ),
                                                          child: Wrap(
                                                            spacing: 12,
                                                            runSpacing: 4,
                                                            children: [
                                                              Text(
                                                                '👁 ${metrics?.impressions ?? 0} vues',
                                                                style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 12, fontWeight: FontWeight.w600),
                                                              ),
                                                              Text(
                                                                '👆 ${metrics?.clicks ?? 0} clics',
                                                                style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.w600),
                                                              ),
                                                              Text(
                                                                'CTR ${(metrics?.ctrPercent ?? 0).toStringAsFixed(1).replaceAll('.', ',')} %',
                                                                style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.w600),
                                                              ),
                                                              Text(
                                                                '👤 ${metrics?.uniqueClickers ?? 0} client(s) cliqueur(s)',
                                                                style: const TextStyle(color: Colors.white70, fontSize: 12),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        if (dateRangeLabel != null) ...[
                                                          const SizedBox(height: 6),
                                                          Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              const Icon(Icons.date_range, size: 14, color: Colors.white70),
                                                              const SizedBox(width: 4),
                                                              Flexible(
                                                                child: Text(
                                                                  dateRangeLabel,
                                                                  style: const TextStyle(
                                                                    color: Colors.white,
                                                                    fontSize: 12,
                                                                    fontWeight: FontWeight.w600,
                                                                    shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                        const SizedBox(height: 4),
                                                        Text(
                                                          'Action: ${carousel.actionType.name} ${carousel.actionPayload != null ? '(${carousel.actionPayload})' : ''}',
                                                          style: const TextStyle(
                                                            color: Colors.white70,
                                                            fontSize: 12,
                                                            shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  trailing: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      IconButton(
                                                        icon: const Icon(Icons.edit, color: Colors.white),
                                                        onPressed: () => _showEditCarouselDialog(context, carousel),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(Icons.delete, color: Colors.redAccent),
                                                        onPressed: () => _deleteCarousel(carousel.id),
                                                      ),
                                                      const Icon(Icons.drag_handle, color: Colors.white54),
                                                    ],
                                                  ),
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
}
