import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

class _SectionDraft {
  final String id;
  final TextEditingController titleCtrl;
  final TextEditingController contentCtrl;
  bool isWarning;

  _SectionDraft({
    required this.id,
    required String title,
    required String content,
    this.isWarning = false,
  })  : titleCtrl = TextEditingController(text: title),
        contentCtrl = TextEditingController(text: content);

  factory _SectionDraft.fromModel(LegalSectionItem item) => _SectionDraft(
        id: item.id,
        title: item.title,
        content: item.content,
        isWarning: item.isWarning,
      );

  LegalSectionItem toModel() => LegalSectionItem(
        id: id,
        title: titleCtrl.text.trim(),
        content: contentCtrl.text.trim(),
        isWarning: isWarning,
      );

  void dispose() {
    titleCtrl.dispose();
    contentCtrl.dispose();
  }
}

class _PlanDraft {
  final String id;
  final TextEditingController titleCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController periodCtrl;
  final TextEditingController featuresCtrl;
  String accentColorHex;
  bool isPopular;

  _PlanDraft({
    required this.id,
    required String title,
    required String price,
    required String periodLabel,
    required List<String> features,
    this.accentColorHex = '#F59E0B',
    this.isPopular = false,
  })  : titleCtrl = TextEditingController(text: title),
        priceCtrl = TextEditingController(text: price),
        periodCtrl = TextEditingController(text: periodLabel),
        featuresCtrl = TextEditingController(text: features.join('\n'));

  factory _PlanDraft.fromModel(LegalSubscriptionPlanItem item) => _PlanDraft(
        id: item.id,
        title: item.title,
        price: item.price,
        periodLabel: item.periodLabel,
        features: item.features,
        accentColorHex: item.accentColorHex,
        isPopular: item.isPopular,
      );

  LegalSubscriptionPlanItem toModel() {
    final features = featuresCtrl.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return LegalSubscriptionPlanItem(
      id: id,
      title: titleCtrl.text.trim(),
      price: priceCtrl.text.trim(),
      periodLabel:
          periodCtrl.text.trim().isNotEmpty ? periodCtrl.text.trim() : '/mois',
      accentColorHex: accentColorHex,
      isPopular: isPopular,
      features: features,
    );
  }

  void dispose() {
    titleCtrl.dispose();
    priceCtrl.dispose();
    periodCtrl.dispose();
    featuresCtrl.dispose();
  }
}

class LegalDocumentsTab extends StatefulWidget {
  const LegalDocumentsTab({super.key});

  @override
  State<LegalDocumentsTab> createState() => _LegalDocumentsTabState();
}

class _LegalDocumentsTabState extends State<LegalDocumentsTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isUsingDefaults = true;
  bool _hasChanges = false;
  String? _loadError;

  DateTime? _updatedAt;
  String _updatedBy = '';

  final _versionCtrl = TextEditingController();
  final _cguHeaderCtrl = TextEditingController();
  final _refundHeaderCtrl = TextEditingController();
  final _subsHeaderCtrl = TextEditingController();
  final _subsNoteCtrl = TextEditingController();
  final _mentionsHeaderCtrl = TextEditingController();

  List<_SectionDraft> _cguSections = [];
  List<_SectionDraft> _refundSections = [];
  List<_PlanDraft> _subscriptionPlans = [];
  List<_SectionDraft> _mentionsSections = [];

  int _idCounter = 0;

  String _nextId(String prefix) {
    _idCounter++;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_idCounter';
  }

  DocumentReference<Map<String, dynamic>> get _docRef =>
      FirebaseFirestore.instance
          .collection('settings')
          .doc(LegalDocumentsConfig.firestoreDocId);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadDocuments();
  }

  @override
  void dispose() {
    _disposeDraftLists();
    _versionCtrl.dispose();
    _cguHeaderCtrl.dispose();
    _refundHeaderCtrl.dispose();
    _subsHeaderCtrl.dispose();
    _subsNoteCtrl.dispose();
    _mentionsHeaderCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _disposeDraftLists() {
    for (final s in _cguSections) {
      s.dispose();
    }
    for (final s in _refundSections) {
      s.dispose();
    }
    for (final p in _subscriptionPlans) {
      p.dispose();
    }
    for (final s in _mentionsSections) {
      s.dispose();
    }
    _cguSections = [];
    _refundSections = [];
    _subscriptionPlans = [];
    _mentionsSections = [];
  }

  void _applyConfig(LegalDocumentsConfig config, {required bool isDefault}) {
    _disposeDraftLists();

    _versionCtrl.text = config.version;
    _cguHeaderCtrl.text = config.cguHeaderTitle;
    _refundHeaderCtrl.text = config.refundHeaderTitle;
    _subsHeaderCtrl.text = config.subscriptionsHeaderTitle;
    _subsNoteCtrl.text = config.subscriptionsNote;
    _mentionsHeaderCtrl.text = config.mentionsHeaderTitle;

    _cguSections = config.cguSections.map(_SectionDraft.fromModel).toList();
    _refundSections =
        config.refundSections.map(_SectionDraft.fromModel).toList();
    _subscriptionPlans =
        config.subscriptionPlans.map(_PlanDraft.fromModel).toList();
    _mentionsSections =
        config.mentionsSections.map(_SectionDraft.fromModel).toList();

    _updatedAt = config.updatedAt;
    _updatedBy = config.updatedBy;
    _isUsingDefaults = isDefault;
  }

  void _markDirty() {
    if (!_hasChanges) {
      setState(() => _hasChanges = true);
    }
  }

  Future<void> _loadDocuments() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final snap = await _docRef.get();
      if (!mounted) return;
      if (snap.exists && snap.data() != null && snap.data()!.isNotEmpty) {
        final cfg = LegalDocumentsConfig.fromJson(snap.data());
        setState(() {
          _applyConfig(cfg, isDefault: false);
          _hasChanges = false;
          _isLoading = false;
        });
      } else {
        setState(() {
          _applyConfig(LegalDocumentsConfig.defaults, isDefault: true);
          _hasChanges = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _applyConfig(LegalDocumentsConfig.defaults, isDefault: true);
        _isLoading = false;
      });
    }
  }

  LegalDocumentsConfig _buildConfigFromDraft() {
    final version = _versionCtrl.text.trim();
    return LegalDocumentsConfig(
      version: version.isNotEmpty ? version : '1.0',
      updatedAt: _updatedAt,
      updatedBy: _updatedBy,
      cguHeaderTitle: _cguHeaderCtrl.text.trim(),
      cguSections: _cguSections.map((s) => s.toModel()).toList(),
      refundHeaderTitle: _refundHeaderCtrl.text.trim(),
      refundSections: _refundSections.map((s) => s.toModel()).toList(),
      subscriptionsHeaderTitle: _subsHeaderCtrl.text.trim(),
      subscriptionPlans: _subscriptionPlans.map((p) => p.toModel()).toList(),
      subscriptionsNote: _subsNoteCtrl.text.trim(),
      mentionsHeaderTitle: _mentionsHeaderCtrl.text.trim(),
      mentionsSections: _mentionsSections.map((s) => s.toModel()).toList(),
    );
  }

  Future<void> _saveAndPublish() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final author = FirebaseAuth.instance.currentUser?.email ?? 'Admin';
      final config = _buildConfigFromDraft();
      final payload = <String, dynamic>{
        ...config.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': author,
      };
      await _docRef.set(payload, SetOptions(merge: true));
      if (!mounted) return;
      setState(() {
        _updatedAt = DateTime.now();
        _updatedBy = author;
        _isUsingDefaults = false;
        _hasChanges = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Conditions générales enregistrées et publiées dans l\'application.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la publication : $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmResetDefaults() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text(
          'Réinitialiser par défaut ?',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Le brouillon actuel sera remplacé par les textes par défaut d\'OpenFood. Vous pourrez encore modifier avant de cliquer sur « Enregistrer & Publier ».',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent),
            child: const Text('Réinitialiser', style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      setState(() {
        _applyConfig(LegalDocumentsConfig.defaults, isDefault: true);
        _hasChanges = true;
      });
    }
  }

  String _formatDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  void _moveItem<T>(List<T> list, int from, int to) {
    if (to < 0 || to >= list.length || from == to) return;
    setState(() {
      final item = list.removeAt(from);
      list.insert(to, item);
      _hasChanges = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 750;
        final pad = isMobile ? 12.0 : 24.0;

        if (_isLoading) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
          );
        }

        return Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(isMobile),
              if (_loadError != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    'Impossible de charger la version publiée ($_loadError). Affichage du modèle par défaut.',
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  indicatorColor: AppTheme.emeraldGreen,
                  indicatorWeight: 3,
                  labelColor: AppTheme.emeraldGreen,
                  unselectedLabelColor: Colors.white60,
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  tabs: [
                    Tab(text: 'CGU / CGV (${_cguSections.length})'),
                    Tab(text: 'Remboursements (${_refundSections.length})'),
                    Tab(text: 'Abonnements Win (${_subscriptionPlans.length})'),
                    Tab(text: 'Mentions & RGPD (${_mentionsSections.length})'),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildSectionsEditor(
                      headerCtrl: _cguHeaderCtrl,
                      sections: _cguSections,
                      prefix: 'cgu',
                      addLabel: 'Ajouter un article',
                    ),
                    _buildSectionsEditor(
                      headerCtrl: _refundHeaderCtrl,
                      sections: _refundSections,
                      prefix: 'refund',
                      addLabel: 'Ajouter une section',
                    ),
                    _buildSubscriptionsEditor(),
                    _buildSectionsEditor(
                      headerCtrl: _mentionsHeaderCtrl,
                      sections: _mentionsSections,
                      prefix: 'mentions',
                      addLabel: 'Ajouter une section',
                      footerInfo:
                          'La carte d\'attribution technique Cooking Data reste automatiquement affichée en bas de l\'onglet « Mentions & RGPD » dans l\'application.',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(bool isMobile) {
    final String statusLabel = _isUsingDefaults
        ? 'Modèle par défaut non encore publié'
        : 'v${_versionCtrl.text.trim().isNotEmpty ? _versionCtrl.text.trim() : "1.0"}'
            '${_updatedAt != null ? " • Mis à jour le ${_formatDate(_updatedAt!)}" : ""}'
            '${_updatedBy.isNotEmpty ? " par $_updatedBy" : ""}';

    return Wrap(
      spacing: 12,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.gavel_rounded, color: AppTheme.emeraldGreen, size: 24),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'CGU & Conditions de l\'Application',
                    style: TextStyle(
                      fontSize: isMobile ? 19 : 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _isUsingDefaults
                        ? Colors.amberAccent.withValues(alpha: 0.14)
                        : AppTheme.emeraldGreen.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _isUsingDefaults
                          ? Colors.amberAccent.withValues(alpha: 0.5)
                          : AppTheme.emeraldGreen.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      color: _isUsingDefaults ? Colors.amberAccent : AppTheme.emeraldGreen,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_hasChanges)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orangeAccent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6)),
                    ),
                    child: const Text(
                      'Modifications non publiées',
                      style: TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 110,
              child: TextField(
                controller: _versionCtrl,
                onChanged: (_) => _markDirty(),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Version',
                  hintText: '1.0',
                  labelStyle: TextStyle(color: Colors.white60, fontSize: 12),
                  hintStyle: TextStyle(color: Colors.white30),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
            ),
            IconButton(
              onPressed: _isSaving ? null : _loadDocuments,
              tooltip: 'Recharger depuis Firestore',
              icon: const Icon(Icons.refresh, color: Colors.white70),
            ),
            OutlinedButton.icon(
              onPressed: _isSaving ? null : _confirmResetDefaults,
              icon: const Icon(Icons.restore, size: 18),
              label: Text(isMobile ? 'Défaut' : 'Réinitialiser par défaut'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.amberAccent,
                side: const BorderSide(color: Colors.amberAccent),
                padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: 12),
              ),
            ),
            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveAndPublish,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.publish_rounded, size: 18),
              label: Text(isMobile ? 'Publier' : 'Enregistrer & Publier'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emeraldGreen,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSectionsEditor({
    required TextEditingController headerCtrl,
    required List<_SectionDraft> sections,
    required String prefix,
    required String addLabel,
    String? footerInfo,
  }) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        GlassContainer(
          padding: const EdgeInsets.all(14),
          child: TextField(
            controller: headerCtrl,
            onChanged: (_) => _markDirty(),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
              labelText: 'Titre de l\'en-tête',
              labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (sections.isEmpty)
          const GlassContainer(
            padding: EdgeInsets.all(20),
            child: Center(
              child: Text(
                'Aucun article dans cette section. Cliquez sur le bouton ci-dessous pour en ajouter.',
                style: TextStyle(color: Colors.white54),
              ),
            ),
          ),
        ...sections.asMap().entries.map((entry) {
          final index = entry.key;
          final draft = entry.value;
          return Padding(
            key: ValueKey(draft.id),
            padding: const EdgeInsets.only(bottom: 14),
            child: GlassContainer(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: draft.isWarning
                                ? Colors.redAccent.withValues(alpha: 0.2)
                                : AppTheme.emeraldGreen.withValues(alpha: 0.2),
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: draft.isWarning ? Colors.redAccent : AppTheme.emeraldGreen,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            draft.isWarning ? 'Encadré d\'avertissement' : 'Article',
                            style: TextStyle(
                              color: draft.isWarning ? Colors.redAccent : Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Avertissement',
                            style: TextStyle(color: Colors.white60, fontSize: 12),
                          ),
                          Switch(
                            value: draft.isWarning,
                            activeThumbColor: Colors.redAccent,
                            onChanged: (val) => setState(() {
                              draft.isWarning = val;
                              _hasChanges = true;
                            }),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_upward, size: 18),
                            color: index > 0 ? Colors.white70 : Colors.white24,
                            tooltip: 'Monter',
                            onPressed: index > 0 ? () => _moveItem(sections, index, index - 1) : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_downward, size: 18),
                            color: index < sections.length - 1 ? Colors.white70 : Colors.white24,
                            tooltip: 'Descendre',
                            onPressed: index < sections.length - 1
                                ? () => _moveItem(sections, index, index + 1)
                                : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            tooltip: 'Supprimer cet article',
                            onPressed: () {
                              setState(() {
                                final removed = sections.removeAt(index);
                                removed.dispose();
                                _hasChanges = true;
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: draft.titleCtrl,
                    onChanged: (_) => _markDirty(),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Titre de l\'article',
                      labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: draft.contentCtrl,
                    onChanged: (_) => _markDirty(),
                    minLines: 4,
                    maxLines: 14,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.45),
                    decoration: const InputDecoration(
                      labelText: 'Contenu',
                      alignLabelWithHint: true,
                      labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () {
              setState(() {
                sections.add(
                  _SectionDraft(
                    id: _nextId(prefix),
                    title: 'Nouvel article',
                    content: '',
                  ),
                );
                _hasChanges = true;
              });
            },
            icon: const Icon(Icons.add, size: 18),
            label: Text(addLabel),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.emeraldGreen,
              side: const BorderSide(color: AppTheme.emeraldGreen),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ),
        if (footerInfo != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amberAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Colors.amberAccent, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    footerInfo,
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSubscriptionsEditor() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        GlassContainer(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              TextField(
                controller: _subsHeaderCtrl,
                onChanged: (_) => _markDirty(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  labelText: 'Titre de l\'en-tête',
                  labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _subsNoteCtrl,
                onChanged: (_) => _markDirty(),
                minLines: 2,
                maxLines: 6,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: const InputDecoration(
                  labelText: 'Note / Conditions d\'abonnement (optionnel)',
                  alignLabelWithHint: true,
                  hintText: 'Ex : Sans engagement, résiliable à tout moment...',
                  hintStyle: TextStyle(color: Colors.white30),
                  labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_subscriptionPlans.isEmpty)
          const GlassContainer(
            padding: EdgeInsets.all(20),
            child: Center(
              child: Text(
                'Aucune formule d\'abonnement renseignée.',
                style: TextStyle(color: Colors.white54),
              ),
            ),
          ),
        ..._subscriptionPlans.asMap().entries.map((entry) {
          final index = entry.key;
          final plan = entry.value;
          final accentColor = Color(
            ProductBadgeHelper.parseHexColorInt(plan.accentColorHex, fallback: 0xFFF59E0B),
          );
          return Padding(
            key: ValueKey(plan.id),
            padding: const EdgeInsets.only(bottom: 14),
            child: GlassContainer(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.workspace_premium_rounded, color: accentColor, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Formule ${index + 1}',
                            style: TextStyle(color: accentColor, fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Populaire', style: TextStyle(color: Colors.white60, fontSize: 12)),
                          Switch(
                            value: plan.isPopular,
                            activeThumbColor: accentColor,
                            onChanged: (val) => setState(() {
                              plan.isPopular = val;
                              _hasChanges = true;
                            }),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_upward, size: 18),
                            color: index > 0 ? Colors.white70 : Colors.white24,
                            tooltip: 'Monter',
                            onPressed: index > 0
                                ? () => _moveItem(_subscriptionPlans, index, index - 1)
                                : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_downward, size: 18),
                            color: index < _subscriptionPlans.length - 1 ? Colors.white70 : Colors.white24,
                            tooltip: 'Descendre',
                            onPressed: index < _subscriptionPlans.length - 1
                                ? () => _moveItem(_subscriptionPlans, index, index + 1)
                                : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            tooltip: 'Supprimer cette formule',
                            onPressed: () {
                              setState(() {
                                final removed = _subscriptionPlans.removeAt(index);
                                removed.dispose();
                                _hasChanges = true;
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: plan.titleCtrl,
                          onChanged: (_) => _markDirty(),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Nom de la formule',
                            labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: plan.priceCtrl,
                          onChanged: (_) => _markDirty(),
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Prix (ex: 2,99 €)',
                            labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: plan.periodCtrl,
                          onChanged: (_) => _markDirty(),
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Période',
                            hintText: '/mois',
                            labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                          ),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Or'),
                        selected: plan.accentColorHex.toUpperCase() == '#F59E0B',
                        selectedColor: const Color(0xFFF59E0B).withValues(alpha: 0.25),
                        backgroundColor: Colors.white10,
                        labelStyle: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold),
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        onSelected: (_) => setState(() {
                          plan.accentColorHex = '#F59E0B';
                          _hasChanges = true;
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Vert'),
                        selected: plan.accentColorHex.toUpperCase() == '#22C55E',
                        selectedColor: const Color(0xFF22C55E).withValues(alpha: 0.25),
                        backgroundColor: Colors.white10,
                        labelStyle: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                        side: const BorderSide(color: Color(0xFF22C55E)),
                        onSelected: (_) => setState(() {
                          plan.accentColorHex = '#22C55E';
                          _hasChanges = true;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: plan.featuresCtrl,
                    onChanged: (_) => _markDirty(),
                    minLines: 3,
                    maxLines: 10,
                    style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                    decoration: const InputDecoration(
                      labelText: 'Avantages (1 ligne = 1 avantage)',
                      alignLabelWithHint: true,
                      labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _subscriptionPlans.add(
                  _PlanDraft(
                    id: _nextId('plan'),
                    title: 'Nouvelle formule',
                    price: '0,00 €',
                    periodLabel: '/mois',
                    features: const [],
                  ),
                );
                _hasChanges = true;
              });
            },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Ajouter une formule'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.emeraldGreen,
              side: const BorderSide(color: AppTheme.emeraldGreen),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }
}
