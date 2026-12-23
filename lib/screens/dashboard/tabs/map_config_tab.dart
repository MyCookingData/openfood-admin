import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

class MapConfigTab extends StatefulWidget {
  const MapConfigTab({super.key});

  @override
  State<MapConfigTab> createState() => _MapConfigTabState();
}

class _MapConfigTabState extends State<MapConfigTab> {
  final _apiKeyCtrl = TextEditingController();
  final _customLightUrlCtrl = TextEditingController();
  final _customDarkUrlCtrl = TextEditingController();

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _configSub;
  MapTileProviderType _provider = MapTileProviderType.osm;
  DateTime? _updatedAt;
  String _updatedBy = '';

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDirty = false;
  bool _obscureApiKey = true;
  int _previewNonce = 0;

  @override
  void initState() {
    super.initState();
    _configSub = FirebaseFirestore.instance
        .collection('settings')
        .doc(MapConfigModel.firestoreDocId)
        .snapshots()
        .listen(
      (snap) {
        final cfg = snap.exists
            ? MapConfigModel.fromJson(snap.data())
            : MapConfigModel.defaults();
        if (!mounted) return;
        setState(() {
          _updatedAt = cfg.updatedAt;
          _updatedBy = cfg.updatedBy;
          if (!_isDirty || _isLoading) {
            _provider = cfg.provider;
            _apiKeyCtrl.text = cfg.apiKey;
            _customLightUrlCtrl.text = cfg.customLightUrlTemplate;
            _customDarkUrlCtrl.text = cfg.customDarkUrlTemplate;
            _isDirty = false;
          }
          _isLoading = false;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _isLoading = false);
      },
    );
  }

  @override
  void dispose() {
    _configSub?.cancel();
    _apiKeyCtrl.dispose();
    _customLightUrlCtrl.dispose();
    _customDarkUrlCtrl.dispose();
    super.dispose();
  }

  MapConfigModel get _draftConfig => MapConfigModel(
        provider: _provider,
        apiKey: _apiKeyCtrl.text.trim(),
        customLightUrlTemplate: _customLightUrlCtrl.text.trim(),
        customDarkUrlTemplate: _customDarkUrlCtrl.text.trim(),
        updatedAt: _updatedAt,
        updatedBy: _updatedBy,
      );

  InputDecoration _inputDeco(String label, {String? helperText, Widget? suffixIcon}) {
    return InputDecoration(
      labelText: label,
      helperText: helperText,
      helperMaxLines: 2,
      helperStyle: const TextStyle(color: Colors.white54, fontSize: 12),
      labelStyle: const TextStyle(color: Colors.white70),
      filled: true,
      fillColor: Colors.black.withValues(alpha: 0.25),
      suffixIcon: suffixIcon,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
      ),
    );
  }

  String _helperTextForProvider(MapTileProviderType provider) {
    switch (provider) {
      case MapTileProviderType.osm:
        return 'Aucune clé requise. Idéal par défaut sans frais et sans filigrane.';
      case MapTileProviderType.carto:
        return 'Clé API gratuite (jusqu\'à 1 M requêtes/mois) sur https://carto.com/basemaps/apikey — injectée via ?key=...';
      case MapTileProviderType.maptiler:
        return 'Clé API depuis cloud.maptiler.com — injectée via ?key=...';
      case MapTileProviderType.stadia:
        return 'Clé API depuis client.stadiamaps.com — injectée via ?api_key=...';
      case MapTileProviderType.mapbox:
        return 'Access Token (pk.xxx) depuis account.mapbox.com — injecté via ?access_token=...';
      case MapTileProviderType.custom:
        return 'Optionnel : inséré à la place de {apiKey} dans vos modèles d\'URL.';
    }
  }

  String _formatDateFr(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} à ${two(dt.hour)}h${two(dt.minute)}';
  }

  Future<void> _saveConfig() async {
    setState(() => _isSaving = true);
    try {
      final userEmail = FirebaseAuth.instance.currentUser?.email ?? 'admin';
      await FirebaseFirestore.instance
          .collection('settings')
          .doc(MapConfigModel.firestoreDocId)
          .set({
        'provider': _provider.name,
        'apiKey': _apiKeyCtrl.text.trim(),
        'customLightUrlTemplate': _customLightUrlCtrl.text.trim(),
        'customDarkUrlTemplate': _customDarkUrlCtrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': userEmail,
      });
      if (!mounted) return;
      setState(() {
        _isDirty = false;
        _previewNonce++;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppTheme.emeraldGreen,
          content: Text(
            'Configuration carte enregistrée. Active immédiatement sur Android et iOS.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text(
            'Erreur lors de l\'enregistrement : $e',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildStatusBanner(MapConfigModel draft) {
    final spec = draft.resolveTileSpec(dark: false);
    final isFallback = spec.isFallbackToOsm;
    final accent = isFallback ? Colors.orangeAccent : AppTheme.emeraldGreen;

    final String title = isFallback
        ? 'Bascule automatique active vers OpenStreetMap'
        : 'Fournisseur actif : ${draft.provider.shortName}';
    final String detail = isFallback
        ? '${draft.provider.shortName} est sélectionné mais aucune clé API n\'est renseignée. L\'application affiche automatiquement OpenStreetMap sans filigrane "API Key required".'
        : (draft.provider == MapTileProviderType.osm
            ? 'Les tuiles OpenStreetMap sont servies gratuitement sans clé API (filtre sombre automatique sur la carte Livreur).'
            : 'Les requêtes de l\'application utilisent votre clé API ${draft.provider.shortName} en temps réel.');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isFallback ? Icons.warning_amber_rounded : Icons.check_circle_outline,
            color: accent,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTilePreviewCard({
    required String label,
    required String url,
    required bool applyDarkFilter,
  }) {
    final sep = url.contains('?') ? '&' : '?';
    final cacheBustedUrl = '$url${sep}_t=$_previewNonce';

    Widget tileImage = Image.network(
      cacheBustedUrl,
      key: ValueKey(cacheBustedUrl),
      width: 220,
      height: 220,
      fit: BoxFit.cover,
      headers: const {'Accept': 'image/png,image/jpeg,image/*'},
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          width: 220,
          height: 220,
          child: Center(
            child: CircularProgressIndicator(color: AppTheme.emeraldGreen, strokeWidth: 2),
          ),
        );
      },
      errorBuilder: (context, error, stack) {
        return Container(
          width: 220,
          height: 220,
          padding: const EdgeInsets.all(14),
          color: const Color(0xFF2B1214),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.broken_image_outlined, color: Colors.redAccent, size: 32),
              SizedBox(height: 8),
              Text(
                'Tuile refusée ou inaccessible.\nVérifiez la clé API et le fournisseur.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
            ],
          ),
        );
      },
    );

    if (applyDarkFilter) {
      tileImage = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 185,
          -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 195,
          -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 188,
          0, 0, 0, 1, 0,
        ]),
        child: tileImage,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white24),
              borderRadius: BorderRadius.circular(12),
            ),
            child: tileImage,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draftConfig;
    final lightSpec = draft.resolveTileSpec(dark: false);
    final darkSpec = draft.resolveTileSpec(dark: true);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

        if (_isLoading) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.all(isMobile ? 12 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Configuration Carte & Clé API',
                        style: TextStyle(
                          fontSize: isMobile ? 22 : 30,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Synchronisée en temps réel avec Android & iOS (aucune republication sur les stores nécessaire).',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveConfig,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(_isSaving ? 'Enregistrement...' : 'Enregistrer la configuration'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 22, vertical: 14),
                    ),
                  ),
                ],
              ),
              if (_updatedAt != null || _updatedBy.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Dernière mise à jour : ${_updatedAt != null ? _formatDateFr(_updatedAt!) : '—'}'
                  '${_updatedBy.isNotEmpty ? ' par $_updatedBy' : ''}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              _buildStatusBanner(draft),
              const SizedBox(height: 18),
              GlassContainer(
                padding: EdgeInsets.all(isMobile ? 16 : 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Fournisseur de tuiles cartographiques',
                      style: TextStyle(
                        color: AppTheme.emeraldGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<MapTileProviderType>(
                      initialValue: _provider,
                      dropdownColor: const Color(0xFF141E16),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: _inputDeco('Fournisseur de carte'),
                      items: MapTileProviderType.values.map((type) {
                        return DropdownMenuItem<MapTileProviderType>(
                          value: type,
                          child: Text(type.displayName, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _provider = val;
                            _isDirty = true;
                          });
                        }
                      },
                    ),
                    if (_provider != MapTileProviderType.osm) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _apiKeyCtrl,
                        obscureText: _obscureApiKey,
                        style: const TextStyle(color: Colors.white),
                        decoration: _inputDeco(
                          _provider == MapTileProviderType.mapbox
                              ? 'Access Token Mapbox'
                              : 'Clé API ${_provider.shortName}',
                          helperText: _helperTextForProvider(_provider),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: _obscureApiKey ? 'Afficher' : 'Masquer',
                                icon: Icon(
                                  _obscureApiKey ? Icons.visibility : Icons.visibility_off,
                                  color: Colors.white60,
                                ),
                                onPressed: () => setState(() => _obscureApiKey = !_obscureApiKey),
                              ),
                              if (_apiKeyCtrl.text.isNotEmpty)
                                IconButton(
                                  tooltip: 'Effacer',
                                  icon: const Icon(Icons.clear, color: Colors.white54),
                                  onPressed: () => setState(() {
                                    _apiKeyCtrl.clear();
                                    _isDirty = true;
                                  }),
                                ),
                            ],
                          ),
                        ),
                        onChanged: (_) => setState(() => _isDirty = true),
                      ),
                    ],
                    if (_provider == MapTileProviderType.custom) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _customLightUrlCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: _inputDeco(
                          'URL modèle — Mode Clair (Client)',
                          helperText: 'Variables supportées : {z}, {x}, {y}, {s}, {r}, {apiKey}',
                        ),
                        onChanged: (_) => setState(() => _isDirty = true),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _customDarkUrlCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: _inputDeco(
                          'URL modèle — Mode Sombre (Livreur, optionnel)',
                          helperText: 'Si vide, le mode clair est réutilisé avec un filtre sombre automatique.',
                        ),
                        onChanged: (_) => setState(() => _isDirty = true),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              GlassContainer(
                padding: EdgeInsets.all(isMobile ? 16 : 22),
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
                            Text(
                              'Aperçu en direct (Martinique)',
                              style: TextStyle(
                                color: AppTheme.emeraldGreen,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Vérifiez qu\'aucun filigrane "API Key required" n\'apparaît avant d\'enregistrer.',
                              style: TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed: () => setState(() => _previewNonce++),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Tester / Actualiser l\'aperçu'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.emeraldGreen,
                            side: const BorderSide(color: AppTheme.emeraldGreen),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 24,
                      runSpacing: 16,
                      children: [
                        _buildTilePreviewCard(
                          label: 'Mode Clair (Sélecteur d\'adresse Client)',
                          url: draft.previewTileUrl(dark: false),
                          applyDarkFilter: lightSpec.needsDarkColorFilter,
                        ),
                        _buildTilePreviewCard(
                          label: 'Mode Sombre (Carte Livreur)',
                          url: draft.previewTileUrl(dark: true),
                          applyDarkFilter: darkSpec.needsDarkColorFilter,
                        ),
                      ],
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
}
