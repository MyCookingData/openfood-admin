import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../theme/app_theme.dart';
import '../services/inventory_sync_service.dart';
import 'glass_container.dart';

/// Gestionnaire complet des types de menus d'un restaurant :
/// - Création / édition manuelle des types de menus
/// - Contenu personnalisable (Accompagnements, Boissons, Desserts, etc.)
/// - Tarification par défaut (+€ ou +%) et arrondi (,49 / ,99 / ,49 ou ,99)
/// - Sélection rapide des produits devenant des menus avec prix réel manuel optionnel
class MenuTypesManagerDialog extends StatefulWidget {
  final RestaurantModel restaurant;
  final List<ProductModel> products;

  const MenuTypesManagerDialog({
    super.key,
    required this.restaurant,
    required this.products,
  });

  static Future<void> show(
    BuildContext context, {
    required RestaurantModel restaurant,
    required List<ProductModel> products,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => MenuTypesManagerDialog(
        restaurant: restaurant,
        products: products,
      ),
    );
  }

  @override
  State<MenuTypesManagerDialog> createState() => _MenuTypesManagerDialogState();
}

class _MenuTypesManagerDialogState extends State<MenuTypesManagerDialog> {
  late List<MenuTypeModel> _menuTypes;
  late List<ProductModel> _productsSnapshot;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _menuTypes = widget.restaurant.menuTypes
        .map((m) => MenuTypeModel.fromJson(m.toJson()))
        .toList();
    _productsSnapshot = List<ProductModel>.from(widget.products);
  }

  String _pricingSummary(MenuTypeModel menu) {
    final val = menu.pricingValue;
    final valStr = val % 1 == 0 ? val.toInt().toString() : val.toStringAsFixed(2);
    final baseStr = menu.pricingMode == MenuPricingModes.percentage
        ? '+$valStr %'
        : '+$valStr €';
    final roundStr = switch (menu.roundingMode) {
      MenuRoundingModes.end49 => ' • Arrondi ,49',
      MenuRoundingModes.end99 => ' • Arrondi ,99',
      MenuRoundingModes.end49Or99 => ' • Arrondi ,49 / ,99',
      _ => '',
    };
    return '$baseStr$roundStr';
  }

  int _assignedProductsCount(String menuTypeId) {
    int count = 0;
    for (final p in _productsSnapshot) {
      if (p.menuConfigs.any((c) => c.enabled && c.menuTypeId == menuTypeId)) {
        count++;
      }
    }
    return count;
  }

  Future<void> _saveMenuTypesOnly() async {
    setState(() => _isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('restaurants')
          .doc(widget.restaurant.id)
          .set(
        {'menuTypes': _menuTypes.map((e) => e.toJson()).toList()},
        SetOptions(merge: true),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur sauvegarde types de menus : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openEditor({MenuTypeModel? existing}) async {
    final result = await showDialog<_MenuEditorResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MenuTypeEditorDialog(
        menuType: existing != null
            ? MenuTypeModel.fromJson(existing.toJson())
            : MenuTypeModel(
                id: 'menu_${DateTime.now().millisecondsSinceEpoch}',
                name: '',
                pricingMode: MenuPricingModes.fixedAmount,
                pricingValue: 3.5,
                roundingMode: MenuRoundingModes.end99,
                contentGroups: [
                  ProductModifierGroup(
                    id: 'grp_side_${DateTime.now().millisecondsSinceEpoch}',
                    name: 'Accompagnement',
                    minSelections: 1,
                    maxSelections: 1,
                    options: [
                      ProductModifierOption(
                        id: 'opt_frites_${DateTime.now().millisecondsSinceEpoch}',
                        name: 'Frites',
                      ),
                    ],
                  ),
                  ProductModifierGroup(
                    id: 'grp_drink_${DateTime.now().millisecondsSinceEpoch + 1}',
                    name: 'Boisson',
                    minSelections: 1,
                    maxSelections: 1,
                    options: [
                      ProductModifierOption(
                        id: 'opt_soda_${DateTime.now().millisecondsSinceEpoch + 1}',
                        name: 'Boisson 33cl au choix',
                      ),
                    ],
                  ),
                ],
              ),
        products: _productsSnapshot,
      ),
    );

    if (result == null) return;

    setState(() => _isSaving = true);
    try {
      final updatedTypes = List<MenuTypeModel>.from(_menuTypes);
      final idx = updatedTypes.indexWhere((m) => m.id == result.menuType.id);
      if (idx != -1) {
        updatedTypes[idx] = result.menuType;
      } else {
        updatedTypes.add(result.menuType);
      }

      // Persister menuTypes sur le restaurant + menuConfigs sur les produits modifiés
      await FirebaseFirestore.instance
          .collection('restaurants')
          .doc(widget.restaurant.id)
          .set(
        {'menuTypes': updatedTypes.map((e) => e.toJson()).toList()},
        SetOptions(merge: true),
      );

      final List<ProductModel> updatedProducts = [];
      final batch = FirebaseFirestore.instance.batch();
      int batchCount = 0;

      for (final p in _productsSnapshot) {
        final cfg = result.productAssignments[p.id];
        final newConfigs = List<ProductMenuOptionConfig>.from(p.menuConfigs);
        newConfigs.removeWhere((c) => c.menuTypeId == result.menuType.id);
        if (cfg != null && cfg.enabled) {
          newConfigs.add(cfg);
        }

        final bool hasAnyMenu = newConfigs.any((c) => c.enabled);
        final bool nextMenuOnly =
            hasAnyMenu ? (result.productMenuOnly[p.id] ?? p.menuOnly) : false;

        final oldRaw = p.menuConfigs.map((e) => e.toJson().toString()).join('|');
        final newRaw = newConfigs.map((e) => e.toJson().toString()).join('|');
        if (oldRaw != newRaw || nextMenuOnly != p.menuOnly) {
          batch.update(
            FirebaseFirestore.instance.collection('products').doc(p.id),
            {
              'menuConfigs': newConfigs.map((e) => e.toJson()).toList(),
              'menuOnly': nextMenuOnly,
            },
          );
          batchCount++;
        }

        updatedProducts.add(ProductModel(
          id: p.id,
          restaurantId: p.restaurantId,
          restaurantName: p.restaurantName,
          category: p.category,
          name: p.name,
          description: p.description,
          image: p.image,
          priceHT: p.priceHT,
          vatRate: p.vatRate,
          badgeText: p.badgeText,
          isAvailable: p.isAvailable,
          linkedInventoryItemId: p.linkedInventoryItemId,
          modifierGroups: p.modifierGroups,
          menuConfigs: newConfigs,
          menuOnly: nextMenuOnly,
          sortOrder: p.sortOrder,
        ));
      }

      if (batchCount > 0) {
        await batch.commit();
      }

      final syncRes = await InventorySyncService.syncRestaurantOptionsToInventory(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
      );
      final syncedMenuTypes = syncRes.updatedMenuTypes.isNotEmpty
          ? syncRes.updatedMenuTypes
          : updatedTypes;

      if (mounted) {
        setState(() {
          _menuTypes = syncedMenuTypes;
          _productsSnapshot = updatedProducts;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Type de menu « ${result.menuType.name} » enregistré !'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur enregistrement : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _duplicateMenuType(MenuTypeModel source) async {
    final copy = MenuTypeModel.fromJson(source.toJson());
    copy.id = 'menu_${DateTime.now().millisecondsSinceEpoch}';
    copy.name = '${source.name} (Copie)';
    setState(() => _menuTypes.add(copy));
    await _saveMenuTypesOnly();
  }

  Future<void> _deleteMenuType(MenuTypeModel target) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Supprimer ce type de menu ?', style: TextStyle(color: Colors.white)),
        content: Text(
          'Voulez-vous supprimer « ${target.name} » ? Les produits qui l’utilisaient ne proposeront plus cette formule.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isSaving = true);
    try {
      final updated = _menuTypes.where((m) => m.id != target.id).toList();
      await FirebaseFirestore.instance
          .collection('restaurants')
          .doc(widget.restaurant.id)
          .set({'menuTypes': updated.map((e) => e.toJson()).toList()}, SetOptions(merge: true));

      final batch = FirebaseFirestore.instance.batch();
      int count = 0;
      final List<ProductModel> updatedProds = [];
      for (final p in _productsSnapshot) {
        if (p.menuConfigs.any((c) => c.menuTypeId == target.id)) {
          final filtered = p.menuConfigs.where((c) => c.menuTypeId != target.id).toList();
          final bool nextMenuOnly =
              filtered.any((c) => c.enabled) ? p.menuOnly : false;
          batch.update(
            FirebaseFirestore.instance.collection('products').doc(p.id),
            {
              'menuConfigs': filtered.map((e) => e.toJson()).toList(),
              if (nextMenuOnly != p.menuOnly) 'menuOnly': nextMenuOnly,
            },
          );
          count++;
          updatedProds.add(ProductModel(
            id: p.id,
            restaurantId: p.restaurantId,
            restaurantName: p.restaurantName,
            category: p.category,
            name: p.name,
            description: p.description,
            image: p.image,
            priceHT: p.priceHT,
            vatRate: p.vatRate,
            badgeText: p.badgeText,
            isAvailable: p.isAvailable,
            linkedInventoryItemId: p.linkedInventoryItemId,
            modifierGroups: p.modifierGroups,
            menuConfigs: filtered,
            menuOnly: nextMenuOnly,
            sortOrder: p.sortOrder,
          ));
        } else {
          updatedProds.add(p);
        }
      }
      if (count > 0) await batch.commit();
      if (mounted) {
        setState(() {
          _menuTypes = updated;
          _productsSnapshot = updatedProds;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur suppression : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final isMobile = screen.width < 700;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 780, maxHeight: screen.height * 0.88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.restaurant_menu, color: AppTheme.emeraldGreen, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Types de Menus du Restaurant',
                          style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Définissez vos formules (contenu, +€ / +%, arrondi ,49 ou ,99) et les produits éligibles.',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white60),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : () => _openEditor(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Créer un type de menu'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                  ),
                  if (_isSaving)
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen)),
                        SizedBox(width: 8),
                        Text('Synchronisation...', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: _menuTypes.isEmpty
                    ? Center(
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.fastfood_outlined, color: Colors.white38, size: 42),
                              SizedBox(height: 12),
                              Text(
                                'Aucun type de menu configuré pour ce restaurant.',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Exemples : « Menu Classique (+3,50 € arrondi ,99) », « Menu XL (+35% arrondi ,49) ».',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _menuTypes.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final menu = _menuTypes[index];
                          final usedCount = _assignedProductsCount(menu.id);
                          final groupsLabel = menu.contentGroups.isEmpty
                              ? 'Aucun groupe de contenu'
                              : menu.contentGroups.map((g) => g.name).join(' + ');

                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: menu.isActive
                                    ? AppTheme.emeraldGreen.withValues(alpha: 0.35)
                                    : Colors.white12,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            menu.name,
                                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              _pricingSummary(menu),
                                              style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 11.5, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          if (!menu.isActive)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: Colors.redAccent.withValues(alpha: 0.18),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: const Text('Inactif', style: TextStyle(color: Colors.redAccent, fontSize: 11)),
                                            ),
                                        ],
                                      ),
                                      if (menu.description.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(menu.description, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                                      ],
                                      const SizedBox(height: 6),
                                      Text(
                                        'Contenu : $groupsLabel',
                                        style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Activé sur $usedCount produit(s)',
                                        style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Modifier & affecter aux produits',
                                      onPressed: _isSaving ? null : () => _openEditor(existing: menu),
                                      icon: const Icon(Icons.edit, color: Colors.lightBlueAccent, size: 20),
                                    ),
                                    IconButton(
                                      tooltip: 'Dupliquer',
                                      onPressed: _isSaving ? null : () => _duplicateMenuType(menu),
                                      icon: const Icon(Icons.copy, color: Colors.amber, size: 19),
                                    ),
                                    IconButton(
                                      tooltip: 'Supprimer',
                                      onPressed: _isSaving ? null : () => _deleteMenuType(menu),
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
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
        ),
      ),
    );
  }
}

class _MenuEditorResult {
  final MenuTypeModel menuType;
  final Map<String, ProductMenuOptionConfig> productAssignments;
  final Map<String, bool> productMenuOnly;

  const _MenuEditorResult({
    required this.menuType,
    required this.productAssignments,
    required this.productMenuOnly,
  });
}

class _MenuTypeEditorDialog extends StatefulWidget {
  final MenuTypeModel menuType;
  final List<ProductModel> products;

  const _MenuTypeEditorDialog({
    required this.menuType,
    required this.products,
  });

  @override
  State<_MenuTypeEditorDialog> createState() => _MenuTypeEditorDialogState();
}

class _MenuTypeEditorDialogState extends State<_MenuTypeEditorDialog> {
  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _pricingValCtrl;
  late String _pricingMode;
  late String _roundingMode;
  late bool _isActive;
  late List<ProductModifierGroup> _contentGroups;

  final Map<String, bool> _productEnabled = {};
  final Map<String, bool> _productMenuOnly = {};
  final Map<String, TextEditingController> _productCustomPriceCtrls = {};
  String _productSearch = '';

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.menuType.name);
    _descCtrl = TextEditingController(text: widget.menuType.description);
    final pv = widget.menuType.pricingValue;
    _pricingValCtrl = TextEditingController(
      text: pv == 0 ? '0' : (pv % 1 == 0 ? pv.toInt().toString() : pv.toStringAsFixed(2)),
    );
    _pricingMode = widget.menuType.pricingMode;
    _roundingMode = widget.menuType.roundingMode;
    _isActive = widget.menuType.isActive;
    _contentGroups = widget.menuType.contentGroups
        .map((g) => ProductModifierGroup.fromJson(g.toJson()))
        .toList();

    for (final p in widget.products) {
      ProductMenuOptionConfig? existingCfg;
      for (final c in p.menuConfigs) {
        if (c.menuTypeId == widget.menuType.id) {
          existingCfg = c;
          break;
        }
      }
      _productEnabled[p.id] = existingCfg?.enabled ?? false;
      _productMenuOnly[p.id] = p.menuOnly;
      final cp = existingCfg?.customMenuPriceTTC;
      _productCustomPriceCtrls[p.id] = TextEditingController(
        text: (cp != null && cp > 0) ? cp.toStringAsFixed(2) : '',
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _pricingValCtrl.dispose();
    for (final c in _productCustomPriceCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  double get _parsedPricingValue =>
      double.tryParse(_pricingValCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;

  MenuTypeModel _buildPreviewModel() => MenuTypeModel(
        id: widget.menuType.id,
        name: _nameCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        contentGroups: _contentGroups,
        pricingMode: _pricingMode,
        pricingValue: _parsedPricingValue,
        roundingMode: _roundingMode,
        isActive: _isActive,
      );

  void _addPresetGroup(String title, List<String> sampleOptions) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _contentGroups.add(ProductModifierGroup(
        id: 'mgrp_${ts}_${_contentGroups.length}',
        name: title,
        minSelections: 1,
        maxSelections: 1,
        options: sampleOptions
            .asMap()
            .entries
            .map((e) => ProductModifierOption(
                  id: 'mopt_${ts}_${e.key}',
                  name: e.value,
                ))
            .toList(),
      ));
    });
  }

  void _submit() {
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Veuillez saisir un nom pour ce type de menu.'), backgroundColor: Colors.redAccent),
      );
      return;
    }

    final Map<String, ProductMenuOptionConfig> assignments = {};
    final Map<String, bool> menuOnlyMap = {};
    for (final p in widget.products) {
      final enabled = _productEnabled[p.id] ?? false;
      if (enabled) {
        final rawCustom = _productCustomPriceCtrls[p.id]?.text.trim().replaceAll(',', '.') ?? '';
        final parsedCustom = rawCustom.isNotEmpty ? double.tryParse(rawCustom) : null;
        assignments[p.id] = ProductMenuOptionConfig(
          menuTypeId: widget.menuType.id,
          enabled: true,
          customMenuPriceTTC: (parsedCustom != null && parsedCustom > 0) ? parsedCustom : null,
        );
      }
      menuOnlyMap[p.id] = _productMenuOnly[p.id] ?? p.menuOnly;
    }

    Navigator.of(context).pop(
      _MenuEditorResult(
        menuType: _buildPreviewModel(),
        productAssignments: assignments,
        productMenuOnly: menuOnlyMap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final previewModel = _buildPreviewModel();
    final filteredProducts = widget.products.where((p) {
      if (_productSearch.isEmpty) return true;
      final q = _productSearch.toLowerCase();
      return p.name.toLowerCase().contains(q) || p.category.toLowerCase().contains(q);
    }).toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 940, maxHeight: screen.height * 0.92),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.menuType.name.isEmpty ? 'Nouveau type de menu' : 'Modifier « ${widget.menuType.name} »',
                      style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white60),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      const TabBar(
                        indicatorColor: AppTheme.emeraldGreen,
                        labelColor: AppTheme.emeraldGreen,
                        unselectedLabelColor: Colors.white60,
                        tabs: [
                          Tab(icon: Icon(Icons.euro, size: 18), text: '1. Nom & Tarif / Arrondi'),
                          Tab(icon: Icon(Icons.lunch_dining_outlined, size: 18), text: '2. Contenu du menu'),
                          Tab(icon: Icon(Icons.checklist, size: 18), text: '3. Produits & Prix réels'),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: TabBarView(
                          children: [
                            // TAB 1 : Nom, +€ / +%, Arrondi ,49 / ,99
                            SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: _nameCtrl,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: const InputDecoration(
                                      labelText: 'Nom du type de menu (saisie manuelle)',
                                      hintText: 'Ex: Menu Classique, Menu XL, Formule Boisson...',
                                      hintStyle: TextStyle(color: Colors.white30),
                                      labelStyle: TextStyle(color: Colors.white60),
                                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _descCtrl,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: const InputDecoration(
                                      labelText: 'Description affichée au client (optionnel)',
                                      hintText: 'Ex: Accompagnement + Boisson 33cl au choix',
                                      hintStyle: TextStyle(color: Colors.white30),
                                      labelStyle: TextStyle(color: Colors.white60),
                                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('Type de menu actif', style: TextStyle(color: Colors.white, fontSize: 14)),
                                    value: _isActive,
                                    activeThumbColor: AppTheme.emeraldGreen,
                                    onChanged: (v) => setState(() => _isActive = v),
                                  ),
                                  const Divider(color: Colors.white12, height: 24),
                                  const Text('Tarification par défaut du menu', style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 15)),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      ChoiceChip(
                                        label: const Text('+ € (Montant fixe ajouté)'),
                                        selected: _pricingMode == MenuPricingModes.fixedAmount,
                                        selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
                                        labelStyle: TextStyle(
                                          color: _pricingMode == MenuPricingModes.fixedAmount ? AppTheme.emeraldGreen : Colors.white70,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        onSelected: (_) => setState(() => _pricingMode = MenuPricingModes.fixedAmount),
                                      ),
                                      ChoiceChip(
                                        label: const Text('+ % (Pourcentage ajouté)'),
                                        selected: _pricingMode == MenuPricingModes.percentage,
                                        selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.25),
                                        labelStyle: TextStyle(
                                          color: _pricingMode == MenuPricingModes.percentage ? AppTheme.emeraldGreen : Colors.white70,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        onSelected: (_) => setState(() => _pricingMode = MenuPricingModes.percentage),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _pricingValCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: const TextStyle(color: Colors.white),
                                    decoration: InputDecoration(
                                      labelText: _pricingMode == MenuPricingModes.percentage
                                          ? 'Pourcentage ajouté au prix du produit (%)'
                                          : 'Montant TTC ajouté par défaut (€)',
                                      suffixText: _pricingMode == MenuPricingModes.percentage ? '%' : '€',
                                      labelStyle: const TextStyle(color: Colors.white60),
                                      enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text('Arrondi par défaut du prix menu', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13.5)),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      _roundChip(MenuRoundingModes.none, 'Aucun (exact)'),
                                      _roundChip(MenuRoundingModes.end49, 'Arrondi à ,49 €'),
                                      _roundChip(MenuRoundingModes.end99, 'Arrondi à ,99 €'),
                                      _roundChip(MenuRoundingModes.end49Or99, 'Plus proche (,49 ou ,99)'),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.28),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.white12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('Aperçu automatique sur 3 exemples :', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 16,
                                          runSpacing: 6,
                                          children: [8.50, 11.00, 14.00].map((sample) {
                                            final finalPrice = previewModel.computeMenuPriceTTC(sample);
                                            return Text(
                                              '${sample.toStringAsFixed(2).replaceAll('.', ',')} € seul → ${finalPrice.toStringAsFixed(2).replaceAll('.', ',')} € en menu',
                                              style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12.5, fontWeight: FontWeight.w600),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // TAB 2 : Contenu du menu
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ActionChip(
                                      avatar: const Icon(Icons.add, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('+ Accompagnement'),
                                      backgroundColor: Colors.white10,
                                      labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
                                      onPressed: () => _addPresetGroup('Accompagnement', ['Frites', 'Frites de patate douce', 'Salade']),
                                    ),
                                    ActionChip(
                                      avatar: const Icon(Icons.add, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('+ Boisson'),
                                      backgroundColor: Colors.white10,
                                      labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
                                      onPressed: () => _addPresetGroup('Boisson', ['Coca-Cola 33cl', 'Ice Tea 33cl', 'Eau 50cl']),
                                    ),
                                    ActionChip(
                                      avatar: const Icon(Icons.add, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('+ Dessert'),
                                      backgroundColor: Colors.white10,
                                      labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
                                      onPressed: () => _addPresetGroup('Dessert', ['Cookie', 'Brownie']),
                                    ),
                                    ActionChip(
                                      avatar: const Icon(Icons.add, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('+ Choix libre'),
                                      backgroundColor: Colors.white10,
                                      labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
                                      onPressed: () => _addPresetGroup('Nouveau choix', ['Option 1']),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Expanded(
                                  child: _contentGroups.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'Ajoutez les éléments inclus dans ce menu (Accompagnement, Boisson, Sauce, Dessert...).',
                                            style: TextStyle(color: Colors.white54),
                                          ),
                                        )
                                      : ListView.builder(
                                          itemCount: _contentGroups.length,
                                          itemBuilder: (context, gIdx) {
                                            final group = _contentGroups[gIdx];
                                            return Card(
                                              color: Colors.white.withValues(alpha: 0.05),
                                              margin: const EdgeInsets.only(bottom: 12),
                                              child: Padding(
                                                padding: const EdgeInsets.all(12),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Expanded(
                                                          child: TextFormField(
                                                            key: ValueKey('g_name_${group.id}'),
                                                            initialValue: group.name,
                                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                                            decoration: const InputDecoration(labelText: 'Nom du composant (ex: Boisson)', labelStyle: TextStyle(color: Colors.white54)),
                                                            onChanged: (v) => group.name = v,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        SizedBox(
                                                          width: 72,
                                                          child: TextFormField(
                                                            key: ValueKey('g_min_${group.id}'),
                                                            initialValue: group.minSelections.toString(),
                                                            keyboardType: TextInputType.number,
                                                            style: const TextStyle(color: Colors.white),
                                                            decoration: const InputDecoration(labelText: 'Min', labelStyle: TextStyle(color: Colors.white54)),
                                                            onChanged: (v) => group.minSelections = int.tryParse(v) ?? 1,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        SizedBox(
                                                          width: 72,
                                                          child: TextFormField(
                                                            key: ValueKey('g_max_${group.id}'),
                                                            initialValue: group.maxSelections.toString(),
                                                            keyboardType: TextInputType.number,
                                                            style: const TextStyle(color: Colors.white),
                                                            decoration: const InputDecoration(labelText: 'Max', labelStyle: TextStyle(color: Colors.white54)),
                                                            onChanged: (v) => group.maxSelections = int.tryParse(v) ?? 1,
                                                          ),
                                                        ),
                                                        IconButton(
                                                          icon: const Icon(Icons.delete, color: Colors.redAccent),
                                                          onPressed: () => setState(() => _contentGroups.removeAt(gIdx)),
                                                        ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 8),
                                                    ...group.options.asMap().entries.map((optEntry) {
                                                      final oIdx = optEntry.key;
                                                      final opt = optEntry.value;
                                                      return Padding(
                                                        padding: const EdgeInsets.only(bottom: 4),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: TextFormField(
                                                                key: ValueKey('o_name_${opt.id}'),
                                                                initialValue: opt.name,
                                                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                                                decoration: const InputDecoration(hintText: 'Nom du choix', hintStyle: TextStyle(color: Colors.white30)),
                                                                onChanged: (v) => opt.name = v,
                                                              ),
                                                            ),
                                                            const SizedBox(width: 8),
                                                            SizedBox(
                                                              width: 90,
                                                              child: TextFormField(
                                                                key: ValueKey('o_price_${opt.id}'),
                                                                initialValue: opt.extraPrice.toString(),
                                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                                                decoration: const InputDecoration(hintText: 'Suppl. +€', hintStyle: TextStyle(color: Colors.white30)),
                                                                onChanged: (v) => opt.extraPrice = double.tryParse(v.replaceAll(',', '.')) ?? 0.0,
                                                              ),
                                                            ),
                                                            if (!opt.isAvailable)
                                                              Container(
                                                                margin: const EdgeInsets.only(left: 6),
                                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                                decoration: BoxDecoration(
                                                                  color: Colors.redAccent.withValues(alpha: 0.2),
                                                                  borderRadius: BorderRadius.circular(6),
                                                                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                                                                ),
                                                                child: const Text(
                                                                  'Rupture',
                                                                  style: TextStyle(color: Colors.redAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                                                                ),
                                                              ),
                                                            IconButton(
                                                              icon: const Icon(Icons.close, size: 16, color: Colors.redAccent),
                                                              onPressed: () => setState(() => group.options.removeAt(oIdx)),
                                                            ),
                                                          ],
                                                        ),
                                                      );
                                                    }),
                                                    TextButton.icon(
                                                      onPressed: () {
                                                        setState(() {
                                                          group.options.add(ProductModifierOption(
                                                            id: 'mopt_${DateTime.now().millisecondsSinceEpoch}_${group.options.length}',
                                                            name: 'Nouveau choix',
                                                          ));
                                                        });
                                                      },
                                                      icon: const Icon(Icons.add, size: 16),
                                                      label: const Text('Ajouter un choix', style: TextStyle(fontSize: 12)),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),

                            // TAB 3 : Produits éligibles + Prix réel manuel
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  style: const TextStyle(color: Colors.white),
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search, color: Colors.white54),
                                    hintText: 'Filtrer un produit (ex: Burger, Pizza...)',
                                    hintStyle: TextStyle(color: Colors.white38),
                                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                  ),
                                  onChanged: (v) => setState(() => _productSearch = v.trim()),
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: filteredProducts.isEmpty
                                      ? const Center(child: Text('Aucun produit trouvé.', style: TextStyle(color: Colors.white54)))
                                      : ListView.separated(
                                          itemCount: filteredProducts.length,
                                          separatorBuilder: (_, _) => const Divider(color: Colors.white10, height: 1),
                                          itemBuilder: (context, index) {
                                            final p = filteredProducts[index];
                                            final baseTTC = MenuTypeModel.round2(p.priceHT * (1 + p.vatRate / 100));
                                            final autoTTC = previewModel.computeMenuPriceTTC(baseTTC);
                                            final enabled = _productEnabled[p.id] ?? false;

                                            return Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 6),
                                              child: Row(
                                                children: [
                                                  Checkbox(
                                                    value: enabled,
                                                    activeColor: AppTheme.emeraldGreen,
                                                    onChanged: (val) => setState(() => _productEnabled[p.id] = val ?? false),
                                                  ),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(p.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
                                                        Text(
                                                          '${p.category} • Seul ${baseTTC.toStringAsFixed(2).replaceAll('.', ',')} € TTC • Auto menu : ${autoTTC.toStringAsFixed(2).replaceAll('.', ',')} €',
                                                          style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (enabled) ...[
                                                    Tooltip(
                                                      message:
                                                          'Désactiver « Seul (à la carte) » : ce produit sera vendu uniquement en menu dans l’application.',
                                                      child: FilterChip(
                                                        label: const Text(
                                                          'Menu seul',
                                                          style: TextStyle(fontSize: 11),
                                                        ),
                                                        selected: _productMenuOnly[p.id] ?? false,
                                                        selectedColor: Colors.deepPurpleAccent
                                                            .withValues(alpha: 0.28),
                                                        checkmarkColor: Colors.white,
                                                        backgroundColor: Colors.white10,
                                                        labelStyle: TextStyle(
                                                          color: (_productMenuOnly[p.id] ?? false)
                                                              ? Colors.white
                                                              : Colors.white60,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                        onSelected: (v) => setState(
                                                          () => _productMenuOnly[p.id] = v,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    SizedBox(
                                                      width: 135,
                                                      child: TextField(
                                                        controller: _productCustomPriceCtrls[p.id],
                                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                                        decoration: InputDecoration(
                                                          isDense: true,
                                                          labelText: 'Prix réel (€)',
                                                          hintText: autoTTC.toStringAsFixed(2),
                                                          hintStyle: const TextStyle(color: Colors.white30),
                                                          labelStyle: const TextStyle(color: Colors.white60, fontSize: 11),
                                                          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                                          focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.save, size: 18),
                    label: const Text('Enregistrer ce type de menu'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roundChip(String mode, String label) {
    final selected = _roundingMode == mode;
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
      onSelected: (_) => setState(() => _roundingMode = mode),
    );
  }
}
