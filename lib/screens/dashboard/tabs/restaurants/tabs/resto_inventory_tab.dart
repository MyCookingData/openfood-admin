import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../../../services/inventory_sync_service.dart';
import '../../../../../theme/app_theme.dart';
import '../../../../../widgets/glass_container.dart';

enum _RestoStockFilter { all, inStock, outOfStock }

enum _RestoInventoryViewMode { optionsAndMenus, dishes }

class RestoInventoryTab extends StatefulWidget {
  final RestaurantModel restaurant;
  const RestoInventoryTab({super.key, required this.restaurant});

  @override
  State<RestoInventoryTab> createState() => _RestoInventoryTabState();
}

class _RestoInventoryTabState extends State<RestoInventoryTab> {
  String _searchQuery = '';
  _RestoStockFilter _filter = _RestoStockFilter.all;
  _RestoInventoryViewMode _viewMode = _RestoInventoryViewMode.optionsAndMenus;
  final Set<String> _busyItemIds = {};
  bool _isSyncing = false;

  Future<void> _syncOptions() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    try {
      final summary = await InventorySyncService.syncRestaurantOptionsToInventory(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
      );
      if (!mounted) return;
      final extraParts = <String>[
        if (summary.mergedDuplicates > 0) '${summary.mergedDuplicates} doublon(s) fusionné(s)',
        if (summary.linkedDirectProducts > 0) '${summary.linkedDirectProducts} plat(s) relié(s)',
      ];
      final extraText = extraParts.isEmpty ? '' : ' • ${extraParts.join(', ')}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synchronisé : ${summary.createdItems} article(s) créé(s), ${summary.linkedMenuOptions} option(s) menu et ${summary.linkedProductOptions} option(s) plat reliées$extraText.',
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur de synchronisation : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _toggleAvailability(
    InventoryItemModel item,
    bool newValue,
  ) async {
    setState(() => _busyItemIds.add(item.id));
    try {
      final res = await InventorySyncService.setItemAvailability(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
        itemId: item.id,
        itemName: item.name,
        isAvailable: newValue,
      );
      if (!mounted) return;
      final stateLabel = newValue ? 'En stock' : 'Rupture';
      final details = res.totalUpdated > 0
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat, ${res.productsUpdated} plat(s) mis à jour'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item.name} : $stateLabel$details'),
          backgroundColor: newValue ? AppTheme.emeraldGreen : Colors.orangeAccent,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(item.id));
    }
  }

  Future<void> _confirmDelete(InventoryItemModel item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Supprimer cet article ?', style: TextStyle(color: Colors.white)),
        content: Text(
          'Voulez-vous supprimer « ${item.name} » de l’inventaire ?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busyItemIds.add(item.id));
    try {
      await InventorySyncService.deleteInventoryItem(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
        itemId: item.id,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur suppression : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(item.id));
    }
  }

  void _openAddDialog() {
    showDialog(
      context: context,
      builder: (_) => _AddRestoInventoryItemDialog(restaurant: widget.restaurant),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queryKeys = InventorySyncService.restaurantKeys(
      widget.restaurant.id,
      widget.restaurant.name,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 650;
        final padding = isMobile ? 14.0 : 24.0;

        return Padding(
          padding: EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Gestion de l\'Inventaire (Stock Synchronisé)',
                        style: TextStyle(color: Colors.white, fontSize: isMobile ? 20 : 24, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Les modifications ici impactent tous les menus et plats qui utilisent cet article.',
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _openAddDialog,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Nouvel article'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isSyncing ? null : _syncOptions,
                        icon: _isSyncing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amberAccent))
                            : const Icon(Icons.sync, size: 18),
                        label: Text(isMobile ? 'Sync' : 'Synchroniser Menus & Plats'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.amberAccent,
                          side: const BorderSide(color: Colors.amberAccent),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _viewModeChip(
                    _RestoInventoryViewMode.optionsAndMenus,
                    'Options & Menus',
                    Icons.tune,
                  ),
                  _viewModeChip(
                    _RestoInventoryViewMode.dishes,
                    'Plats de la carte',
                    Icons.fastfood_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: isMobile ? double.infinity : 280,
                    child: TextField(
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, color: Colors.white54, size: 18),
                        hintText: _viewMode == _RestoInventoryViewMode.dishes
                            ? 'Rechercher un plat...'
                            : 'Rechercher un article...',
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                        focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                    ),
                  ),
                  _filterChip(_RestoStockFilter.all, 'Tous'),
                  _filterChip(_RestoStockFilter.inStock, 'En stock'),
                  _filterChip(_RestoStockFilter.outOfStock, 'Rupture'),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('products')
                      .where('restaurantId', whereIn: queryKeys)
                      .snapshots(),
                  builder: (context, prodSnap) {
                    final allProducts = (prodSnap.data?.docs ?? const []).map((doc) {
                      final data = Map<String, dynamic>.from(doc.data() as Map);
                      data['id'] = doc.id;
                      return ProductModel.fromJson(data);
                    }).toList();

                    if (_viewMode == _RestoInventoryViewMode.dishes) {
                      return _buildDishesView(
                        allProducts,
                        prodSnap.hasError ? prodSnap.error : null,
                        prodSnap.connectionState == ConnectionState.waiting && !prodSnap.hasData,
                        isMobile,
                      );
                    }

                    return StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('inventory_items')
                          .where('restaurantId', whereIn: queryKeys)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent));
                        }
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                        }

                        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                          return const GlassContainer(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: Text(
                                "Aucun article dans l'inventaire. Cliquez sur « Synchroniser Menus & Plats » pour importer vos options.",
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54),
                              ),
                            ),
                          );
                        }

                        final normSearch = InventorySyncHelper.normalizeName(_searchQuery);
                        final items = snapshot.data!.docs.map((doc) {
                          final data = Map<String, dynamic>.from(doc.data() as Map);
                          data['id'] = doc.id;
                          return InventoryItemModel.fromJson(data);
                        }).where((item) {
                          if (normSearch.isNotEmpty &&
                              !InventorySyncHelper.normalizeName(item.name).contains(normSearch)) {
                            return false;
                          }
                          return switch (_filter) {
                            _RestoStockFilter.inStock => item.isAvailable,
                            _RestoStockFilter.outOfStock => !item.isAvailable,
                            _RestoStockFilter.all => true,
                          };
                        }).toList()
                          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

                        if (items.isEmpty) {
                          return const GlassContainer(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('Aucun article ne correspond aux filtres.', style: TextStyle(color: Colors.white54))),
                          );
                        }

                        return ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const Divider(color: Colors.white12),
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final isBusy = _busyItemIds.contains(item.id);
                            final menuCount = InventorySyncHelper.countMenuTypesUsingItem(
                              widget.restaurant.menuTypes,
                              inventoryItemId: item.id,
                              inventoryItemName: item.name,
                            );
                            final productCount = InventorySyncHelper.countProductsUsingItem(
                              allProducts,
                              inventoryItemId: item.id,
                              inventoryItemName: item.name,
                            );
                            final subtitleParts = <String>[
                              item.isAvailable ? 'En stock' : 'Rupture de stock',
                              if (menuCount > 0) '$menuCount menu(s)',
                              if (productCount > 0) '$productCount plat(s)',
                            ];

                            return GlassContainer(
                              padding: const EdgeInsets.all(12),
                              child: ListTile(
                                contentPadding: EdgeInsets.symmetric(horizontal: isMobile ? 6 : 12),
                                leading: Icon(
                                  Icons.inventory_2,
                                  color: item.isAvailable ? AppTheme.emeraldGreen : Colors.redAccent,
                                  size: isMobile ? 26 : 32,
                                ),
                                title: Text(
                                  item.name,
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: isMobile ? 15 : 18),
                                ),
                                subtitle: Text(
                                  subtitleParts.join(' • '),
                                  style: TextStyle(
                                    color: item.isAvailable ? AppTheme.emeraldGreen : Colors.redAccent,
                                    fontSize: isMobile ? 12 : 14,
                                  ),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!isMobile)
                                      const Text('Disponibilité : ', style: TextStyle(color: Colors.white70)),
                                    if (isBusy)
                                      const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen),
                                      )
                                    else
                                      Switch(
                                        value: item.isAvailable,
                                        activeThumbColor: AppTheme.emeraldGreen,
                                        onChanged: (val) => _toggleAvailability(item, val),
                                      ),
                                    IconButton(
                                      tooltip: 'Supprimer',
                                      onPressed: isBusy ? null : () => _confirmDelete(item),
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                    ),
                                  ],
                                ),
                              ),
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

  Future<void> _toggleProduct(ProductModel product, bool newValue) async {
    final busyKey = 'prod:${product.id}';
    setState(() => _busyItemIds.add(busyKey));
    try {
      final res = await InventorySyncService.setProductAvailability(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
        product: product,
        isAvailable: newValue,
      );
      if (!mounted) return;
      final stateLabel = newValue ? 'En stock' : 'Rupture';
      final details = (res.menuOptionsUpdated > 0 || res.productOptionsUpdated > 0)
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat mises à jour'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${product.name} : $stateLabel$details'),
          backgroundColor: newValue ? AppTheme.emeraldGreen : Colors.orangeAccent,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(busyKey));
    }
  }

  Widget _buildDishesView(
    List<ProductModel> allProducts,
    Object? error,
    bool isLoading,
    bool isMobile,
  ) {
    if (error != null) {
      return Text('Erreur: $error', style: const TextStyle(color: Colors.redAccent));
    }
    if (isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
    }
    if (allProducts.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('Aucun plat configuré pour ce restaurant.', style: TextStyle(color: Colors.white54)),
        ),
      );
    }

    final normSearch = InventorySyncHelper.normalizeName(_searchQuery);
    final filtered = allProducts.where((p) {
      if (normSearch.isNotEmpty &&
          !InventorySyncHelper.normalizeName(p.name).contains(normSearch) &&
          !InventorySyncHelper.normalizeName(p.category).contains(normSearch)) {
        return false;
      }
      return switch (_filter) {
        _RestoStockFilter.inStock => p.isAvailable,
        _RestoStockFilter.outOfStock => !p.isAvailable,
        _RestoStockFilter.all => true,
      };
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    if (filtered.isEmpty) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('Aucun plat ne correspond aux filtres.', style: TextStyle(color: Colors.white54))),
      );
    }

    return ListView.separated(
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final product = filtered[index];
        final isBusy = _busyItemIds.contains('prod:${product.id}');
        final menuCount = product.menuConfigs.where((c) => c.enabled).length;

        return GlassContainer(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: product.image.isNotEmpty
                    ? Image.network(
                        product.image,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(Icons.fastfood, color: Colors.white54, size: 32),
                      )
                    : Container(
                        width: 48,
                        height: 48,
                        color: Colors.white10,
                        child: const Icon(Icons.fastfood, color: AppTheme.emeraldGreen, size: 24),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: isMobile ? 14.5 : 16),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(product.category, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                        if (menuCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.amberAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$menuCount formule(s) menu',
                              style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        if (product.hasManualBadge)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: Color(ProductBadgeHelper.parseHexColorInt(product.badgeColorHex)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              product.badgeText,
                              style: TextStyle(
                                color: ProductBadgeHelper.useDarkTextForHex(product.badgeColorHex)
                                    ? const Color(0xFF111827)
                                    : Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!isMobile) ...[
                Text(
                  product.isAvailable ? 'En stock' : 'Rupture',
                  style: TextStyle(
                    color: product.isAvailable ? AppTheme.emeraldGreen : Colors.redAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              isBusy
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen),
                    )
                  : Switch(
                      value: product.isAvailable,
                      activeThumbColor: AppTheme.emeraldGreen,
                      onChanged: (val) => _toggleProduct(product, val),
                    ),
            ],
          ),
        );
      },
    );
  }

  Widget _viewModeChip(_RestoInventoryViewMode mode, String label, IconData icon) {
    final selected = _viewMode == mode;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: selected ? AppTheme.emeraldGreen : Colors.white60),
      label: Text(label),
      selected: selected,
      selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.22),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? AppTheme.emeraldGreen : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12.5,
      ),
      side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white24),
      onSelected: (_) => setState(() => _viewMode = mode),
    );
  }

  Widget _filterChip(_RestoStockFilter value, String label) {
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
}

class _AddRestoInventoryItemDialog extends StatefulWidget {
  final RestaurantModel restaurant;
  const _AddRestoInventoryItemDialog({required this.restaurant});

  @override
  State<_AddRestoInventoryItemDialog> createState() => _AddRestoInventoryItemDialogState();
}

class _AddRestoInventoryItemDialogState extends State<_AddRestoInventoryItemDialog> {
  final _nameCtrl = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty) return;

    setState(() => _isLoading = true);
    try {
      final docRef = FirebaseFirestore.instance.collection('inventory_items').doc();
      final item = InventoryItemModel(
        id: docRef.id,
        restaurantId: widget.restaurant.id,
        name: cleanName,
        isAvailable: true,
      );
      await docRef.set(item.toJson());
      await InventorySyncService.syncRestaurantOptionsToInventory(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: const Text('Nouvel article d\'inventaire', style: TextStyle(color: Colors.white)),
      content: TextField(
        controller: _nameCtrl,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          labelText: 'Nom (ex: Coca-Cola 33cl, Frites)',
          labelStyle: TextStyle(color: Colors.white54),
          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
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
}
