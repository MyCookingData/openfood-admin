import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../../../theme/app_theme.dart';
import '../../../../../services/inventory_sync_service.dart';
import '../../../../../widgets/glass_container.dart';
import '../../../../../widgets/menu_types_manager_dialog.dart';
import '../../../../../widgets/ovh_image_upload_field.dart';

class RestoMenuTab extends StatefulWidget {
  final RestaurantModel restaurant;
  const RestoMenuTab({super.key, required this.restaurant});

  @override
  State<RestoMenuTab> createState() => _RestoMenuTabState();
}

enum _MenuQuickFilter { all, featured, outOfStock }

class _RestoMenuTabState extends State<RestoMenuTab> {
  late Stream<QuerySnapshot> _categoriesStream;
  late Stream<QuerySnapshot> _productsStream;
  _MenuQuickFilter _quickFilter = _MenuQuickFilter.all;

  @override
  void initState() {
    super.initState();
    _categoriesStream = FirebaseFirestore.instance.collection('categories').snapshots();
    _productsStream = _buildProductsStream();
  }

  @override
  void didUpdateWidget(covariant RestoMenuTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurant.id != widget.restaurant.id ||
        oldWidget.restaurant.name != widget.restaurant.name) {
      _productsStream = _buildProductsStream();
    }
  }

  Stream<QuerySnapshot> _buildProductsStream() {
    final ids = <String>{
      widget.restaurant.id,
      if (widget.restaurant.name.isNotEmpty) widget.restaurant.name,
    }.toList();
    return FirebaseFirestore.instance
        .collection('products')
        .where('restaurantId', whereIn: ids)
        .snapshots();
  }

  void _showAddProductDialog(
    BuildContext context,
    Map<String, List<ProductModel>> productsByCategory,
  ) {
    showDialog(
      context: context,
      builder: (_) => _ProductDialog(
        restaurant: widget.restaurant,
        productsByCategory: productsByCategory,
      ),
    );
  }

  void _showEditProductDialog(
    BuildContext context,
    ProductModel product,
    Map<String, List<ProductModel>> productsByCategory,
  ) {
    showDialog(
      context: context,
      builder: (_) => _ProductDialog(
        restaurant: widget.restaurant,
        product: product,
        productsByCategory: productsByCategory,
      ),
    );
  }

  void _showReorderCategoriesDialog(
    BuildContext context,
    List<String> currentCategories,
  ) {
    showDialog(
      context: context,
      builder: (_) => _ReorderCategoriesDialog(
        initialCategories: currentCategories,
        hasCustomOrder: widget.restaurant.categoryOrder.isNotEmpty,
        onSave: _saveCategoryOrder,
      ),
    );
  }

  void _showMenuTypesDialog(BuildContext context, List<ProductModel> allProducts) {
    MenuTypesManagerDialog.show(
      context,
      restaurant: widget.restaurant,
      products: allProducts,
    );
  }

  Future<void> _saveCategoryOrder(List<String> newOrder) async {
    try {
      await FirebaseFirestore.instance
          .collection('restaurants')
          .doc(widget.restaurant.id)
          .set({'categoryOrder': newOrder}, SetOptions(merge: true));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Erreur lors de la sauvegarde de l'ordre des catégories : $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _moveCategory(
    List<String> currentOrder,
    int fromIndex,
    int toIndex,
  ) async {
    if (toIndex < 0 || toIndex >= currentOrder.length || fromIndex == toIndex) return;
    final updated = List<String>.from(currentOrder);
    final moved = updated.removeAt(fromIndex);
    updated.insert(toIndex, moved);
    await _saveCategoryOrder(updated);
  }

  Future<void> _saveProductsOrder(List<ProductModel> orderedProducts) async {
    try {
      final batch = FirebaseFirestore.instance.batch();
      for (int i = 0; i < orderedProducts.length; i++) {
        final docRef = FirebaseFirestore.instance
            .collection('products')
            .doc(orderedProducts[i].id);
        batch.update(docRef, {'sortOrder': i});
      }
      await batch.commit();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Erreur lors de la sauvegarde de l'ordre des produits : $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _onReorderProducts(
    List<ProductModel> catProducts,
    int oldIndex,
    int newIndex,
  ) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;
    final updated = List<ProductModel>.from(catProducts);
    final item = updated.removeAt(oldIndex);
    updated.insert(newIndex, item);
    await _saveProductsOrder(updated);
  }

  Future<void> _moveProduct(
    List<ProductModel> catProducts,
    int fromIndex,
    int toIndex,
  ) async {
    if (toIndex < 0 || toIndex >= catProducts.length || fromIndex == toIndex) return;
    final updated = List<ProductModel>.from(catProducts);
    final item = updated.removeAt(fromIndex);
    updated.insert(toIndex, item);
    await _saveProductsOrder(updated);
  }

  Future<void> _duplicateProduct(
    BuildContext context,
    ProductModel product,
    List<ProductModel> categoryProducts,
  ) async {
    try {
      final docRef = FirebaseFirestore.instance.collection('products').doc();
      final duplicate = ProductModel(
        id: docRef.id,
        restaurantId: product.restaurantId,
        restaurantName: product.restaurantName,
        category: product.category,
        name: '${product.name} (Copie)',
        description: product.description,
        image: product.image,
        priceHT: product.priceHT,
        vatRate: product.vatRate,
        badgeText: product.badgeText,
        badgeColorHex: product.badgeColorHex,
        badgeTextColorHex: product.badgeTextColorHex,
        isFeatured: false,
        isAvailable: product.isAvailable,
        linkedInventoryItemId: product.linkedInventoryItemId,
        modifierGroups: product.modifierGroups,
        menuConfigs: product.menuConfigs,
        menuOnly: product.menuOnly,
        sortOrder: MenuOrderHelper.nextSortOrderForCategory(categoryProducts),
      );
      await docRef.set(duplicate.toJson());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Produit dupliqué avec succès', style: TextStyle(color: Colors.white)), backgroundColor: AppTheme.emeraldGreen));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur: $e')));
      }
    }
  }

  Future<void> _confirmDeleteProduct(BuildContext context, ProductModel product) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Supprimer ce plat ?', style: TextStyle(color: Colors.white)),
        content: Text('Voulez-vous vraiment supprimer "${product.name}" ?', style: const TextStyle(color: Colors.white70)),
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
    if (confirm == true) {
      await FirebaseFirestore.instance.collection('products').doc(product.id).delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

        return StreamBuilder<QuerySnapshot>(
          stream: _categoriesStream,
          builder: (context, catSnapshot) {
            final Map<String, int> globalCategoryOrder = {};
            if (catSnapshot.hasData) {
              for (final doc in catSnapshot.data!.docs) {
                final data = doc.data() as Map<String, dynamic>;
                final name = (data['name'] ?? '').toString().trim();
                final orderVal = (data['order'] as num?)?.toInt();
                if (name.isNotEmpty && orderVal != null) {
                  globalCategoryOrder[name] = orderVal;
                }
              }
            }

            return StreamBuilder<QuerySnapshot>(
              stream: _productsStream,
              builder: (context, snapshot) {
                final docs = snapshot.data?.docs ?? [];
                final products = docs.map((doc) {
                  final data = Map<String, dynamic>.from(doc.data() as Map);
                  data['id'] = doc.id;
                  return ProductModel.fromJson(data);
                }).toList();

                final featuredCount = products.where((p) => p.isFeatured).length;
                final outOfStockCount = products.where((p) => !p.isAvailable).length;

                final filteredProducts = products.where((p) {
                  return switch (_quickFilter) {
                    _MenuQuickFilter.featured => p.isFeatured,
                    _MenuQuickFilter.outOfStock => !p.isAvailable,
                    _MenuQuickFilter.all => true,
                  };
                }).toList();

                final grouped = <String, List<ProductModel>>{};
                for (var p in filteredProducts) {
                  grouped.putIfAbsent(p.category, () => []).add(p);
                }

                final allGrouped = <String, List<ProductModel>>{};
                for (var p in products) {
                  allGrouped.putIfAbsent(p.category, () => []).add(p);
                }

                final sortedCategories = MenuOrderHelper.sortCategories(
                  grouped.keys,
                  restaurantCategoryOrder: widget.restaurant.categoryOrder,
                  globalCategoryOrder: globalCategoryOrder,
                );
                final sortedGrouped = <String, List<ProductModel>>{
                  for (final cat in sortedCategories)
                    cat: MenuOrderHelper.sortProductModels(grouped[cat]!),
                };
                final allSortedGrouped = <String, List<ProductModel>>{
                  for (final entry in allGrouped.entries)
                    entry.key: MenuOrderHelper.sortProductModels(entry.value),
                };

                return Padding(
                  padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Menu & Plats',
                              style: TextStyle(fontSize: isMobile ? 20 : 24, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _showMenuTypesDialog(context, products),
                                  icon: const Icon(Icons.restaurant_menu, size: 18),
                                  label: Text(
                                    isMobile
                                        ? 'Menus (${widget.restaurant.menuTypes.length})'
                                        : 'Types de menus (${widget.restaurant.menuTypes.length})',
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.amberAccent,
                                    side: const BorderSide(color: Colors.amberAccent),
                                    padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 16, vertical: 12),
                                  ),
                                ),
                                if (sortedCategories.length > 1 && _quickFilter == _MenuQuickFilter.all)
                                  OutlinedButton.icon(
                                    onPressed: () => _showReorderCategoriesDialog(context, sortedCategories),
                                    icon: const Icon(Icons.swap_vert, size: 18),
                                    label: Text(isMobile ? 'Ordre cat.' : 'Ordre catégories'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.emeraldGreen,
                                      side: const BorderSide(color: AppTheme.emeraldGreen),
                                      padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 16, vertical: 12),
                                    ),
                                  ),
                                ElevatedButton.icon(
                                  onPressed: () => _showAddProductDialog(context, allSortedGrouped),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: Text(isMobile ? 'Ajouter' : 'Ajouter Plat'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.emeraldGreen,
                                    foregroundColor: Colors.white,
                                    padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: 12),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _buildFilterChip(_MenuQuickFilter.all, 'Tous (${products.length})'),
                            _buildFilterChip(_MenuQuickFilter.featured, 'Mis en avant ($featuredCount)', activeColor: Colors.amberAccent),
                            _buildFilterChip(_MenuQuickFilter.outOfStock, 'Rupture ($outOfStockCount)', activeColor: Colors.redAccent),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            if (snapshot.hasError) {
                              return Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.red));
                            }
                            if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                              return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
                            }
                            if (docs.isEmpty) {
                              return const GlassContainer(
                                padding: EdgeInsets.all(24),
                                child: Center(child: Text("Aucun plat configuré pour ce restaurant.", style: TextStyle(color: Colors.white54))),
                              );
                            }
                            if (filteredProducts.isEmpty) {
                              return GlassContainer(
                                padding: const EdgeInsets.all(24),
                                child: Center(
                                  child: Text(
                                    _quickFilter == _MenuQuickFilter.featured
                                        ? "Aucun plat mis en avant. Cliquez sur l'étoile d'un plat pour l'ajouter à « À la une »."
                                        : "Aucun plat en rupture de stock.",
                                    style: const TextStyle(color: Colors.white54),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              );
                            }

                            return ListView.builder(
                              itemCount: sortedCategories.length,
                              itemBuilder: (context, catIndex) {
                                final category = sortedCategories[catIndex];
                                final catProducts = sortedGrouped[category]!;

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 10.0),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    category.toUpperCase(),
                                                    style: const TextStyle(
                                                      color: AppTheme.emeraldGreen,
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.bold,
                                                      letterSpacing: 1.2,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  '(${catProducts.length})',
                                                  style: const TextStyle(color: Colors.white38, fontSize: 13),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (sortedCategories.length > 1) ...[
                                            IconButton(
                                              icon: const Icon(Icons.arrow_upward, size: 18),
                                              color: catIndex > 0 ? Colors.white70 : Colors.white24,
                                              tooltip: 'Monter la catégorie',
                                              onPressed: catIndex > 0
                                                  ? () => _moveCategory(sortedCategories, catIndex, catIndex - 1)
                                                  : null,
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.arrow_downward, size: 18),
                                              color: catIndex < sortedCategories.length - 1 ? Colors.white70 : Colors.white24,
                                              tooltip: 'Descendre la catégorie',
                                              onPressed: catIndex < sortedCategories.length - 1
                                                  ? () => _moveCategory(sortedCategories, catIndex, catIndex + 1)
                                                  : null,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    ReorderableListView.builder(
                                      key: ValueKey('admin_products_$category'),
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      buildDefaultDragHandles: false,
                                      proxyDecorator: (child, index, animation) => Material(
                                        color: Colors.transparent,
                                        elevation: 6,
                                        shadowColor: Colors.black54,
                                        borderRadius: BorderRadius.circular(12),
                                        child: child,
                                      ),
                                      onReorder: (oldIndex, newIndex) =>
                                          _onReorderProducts(catProducts, oldIndex, newIndex),
                                      itemCount: catProducts.length,
                                      itemBuilder: (context, pIndex) {
                                        final product = catProducts[pIndex];
                                        return Padding(
                                          key: ValueKey(product.id),
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: GlassContainer(
                                            padding: const EdgeInsets.all(12),
                                            child: _buildProductCard(
                                              context,
                                              product,
                                              pIndex,
                                              catProducts,
                                              allSortedGrouped,
                                              isMobile,
                                            ),
                                          ),
                                        );
                                      },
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
          },
        );
      },
    );
  }

  Widget _buildFilterChip(_MenuQuickFilter value, String label, {Color activeColor = AppTheme.emeraldGreen}) {
    final selected = _quickFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: activeColor.withValues(alpha: 0.22),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? activeColor : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12.5,
      ),
      side: BorderSide(color: selected ? activeColor : Colors.white24),
      onSelected: (_) => setState(() => _quickFilter = value),
    );
  }

  Widget _buildManualBadgePill(ProductModel product) {
    final bgColor = Color(ProductBadgeHelper.parseHexColorInt(
      product.badgeColorHex,
      fallback: 0xFF10B981,
    ));
    final fgColor = product.badgeTextColorHex.trim().isNotEmpty
        ? Color(ProductBadgeHelper.parseHexColorInt(product.badgeTextColorHex, fallback: 0xFFFFFFFF))
        : (ProductBadgeHelper.useDarkTextForHex(product.badgeColorHex.isNotEmpty ? product.badgeColorHex : '#10B981')
            ? const Color(0xFF111827)
            : Colors.white);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        product.badgeText.trim(),
        style: TextStyle(color: fgColor, fontSize: 10.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  Future<void> _toggleFeatured(ProductModel product) async {
    try {
      await FirebaseFirestore.instance
          .collection('products')
          .doc(product.id)
          .update({'isFeatured': !product.isFeatured});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur mise en avant : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _toggleProductAvailability(ProductModel product, bool val) async {
    try {
      final res = await InventorySyncService.setProductAvailability(
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
        product: product,
        isAvailable: val,
      );
      if (mounted && (res.menuOptionsUpdated > 0 || res.productOptionsUpdated > 0)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${product.name} : ${val ? "En stock" : "Rupture"} • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat synchronisées',
            ),
            backgroundColor: val ? AppTheme.emeraldGreen : Colors.orangeAccent,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur disponibilité : $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Widget _buildProductCard(
    BuildContext context,
    ProductModel product,
    int productIndex,
    List<ProductModel> categoryProducts,
    Map<String, List<ProductModel>> productsByCategory,
    bool isMobile,
  ) {
    final canMoveUp = productIndex > 0;
    final canMoveDown = productIndex < categoryProducts.length - 1;
    final baseTTC = MenuTypeModel.round2(product.priceHT * (1 + product.vatRate / 100));
    final List<Widget> menuBadges = [];
    if (product.isFeatured) {
      menuBadges.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.amberAccent.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.65)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, color: Colors.amberAccent, size: 12),
              SizedBox(width: 3),
              Text(
                'À la une',
                style: TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      );
    }
    if (product.hasManualBadge) {
      menuBadges.add(_buildManualBadgePill(product));
    }
    for (final cfg in product.menuConfigs) {
      if (!cfg.enabled) continue;
      for (final mt in widget.restaurant.menuTypes) {
        if (mt.id == cfg.menuTypeId) {
          final menuTTC = mt.computeMenuPriceTTC(baseTTC, customMenuPriceTTC: cfg.customMenuPriceTTC);
          final isCustom = cfg.customMenuPriceTTC != null && cfg.customMenuPriceTTC! > 0;
          menuBadges.add(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.amberAccent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.4)),
              ),
              child: Text(
                '${mt.name} • ${menuTTC.toStringAsFixed(2).replaceAll('.', ',')} €${isCustom ? ' (manuel)' : ''}',
                style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
            ),
          );
          break;
        }
      }
    }
    if (product.menuOnly && menuBadges.isNotEmpty) {
      menuBadges.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.deepPurpleAccent.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.deepPurpleAccent.withValues(alpha: 0.6)),
          ),
          child: const Text(
            'Menu uniquement (sans Seul)',
            style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 10.5, fontWeight: FontWeight.bold),
          ),
        ),
      );
    }

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReorderableDragStartListener(
                index: productIndex,
                child: const MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Padding(
                    padding: EdgeInsets.only(right: 8, top: 4, bottom: 4),
                    child: Icon(Icons.drag_handle, color: Colors.white54),
                  ),
                ),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: product.image.isNotEmpty
                    ? Image.network(product.image, width: 64, height: 64, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.fastfood, color: Colors.white54, size: 36))
                    : const CircleAvatar(radius: 32, backgroundColor: Colors.white12, child: Icon(Icons.fastfood, color: AppTheme.emeraldGreen)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          "${product.priceHT.toStringAsFixed(2)} € HT",
                          style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "TVA ${product.vatRate}%",
                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (product.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(product.description, style: const TextStyle(color: Colors.white54, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
          if (menuBadges.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: menuBadges),
          ],
          const Divider(color: Colors.white10, height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Dispo : ', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  Switch(
                    value: product.isAvailable,
                    activeThumbColor: AppTheme.emeraldGreen,
                    onChanged: (val) => _toggleProductAvailability(product, val),
                  ),
                  if (!product.isAvailable)
                    const Text('RUPTURE', style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      product.isFeatured ? Icons.star_rounded : Icons.star_border_rounded,
                      color: product.isFeatured ? Colors.amberAccent : Colors.white54,
                      size: 22,
                    ),
                    tooltip: product.isFeatured ? 'Retirer de À la une' : 'Mettre en avant (À la une)',
                    onPressed: () => _toggleFeatured(product),
                  ),
                  if (categoryProducts.length > 1) ...[
                    IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 18),
                      color: canMoveUp ? Colors.white70 : Colors.white24,
                      tooltip: 'Monter',
                      onPressed: canMoveUp ? () => _moveProduct(categoryProducts, productIndex, productIndex - 1) : null,
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 18),
                      color: canMoveDown ? Colors.white70 : Colors.white24,
                      tooltip: 'Descendre',
                      onPressed: canMoveDown ? () => _moveProduct(categoryProducts, productIndex, productIndex + 1) : null,
                    ),
                  ],
                  IconButton(
                    icon: const Icon(Icons.copy, color: Colors.white70, size: 20),
                    tooltip: 'Dupliquer',
                    onPressed: () => _duplicateProduct(context, product, categoryProducts),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit, color: AppTheme.emeraldGreen, size: 20),
                    tooltip: 'Modifier',
                    onPressed: () => _showEditProductDialog(context, product, productsByCategory),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.redAccent, size: 20),
                    tooltip: 'Supprimer',
                    onPressed: () => _confirmDeleteProduct(context, product),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        ReorderableDragStartListener(
          index: productIndex,
          child: const MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.drag_handle, color: Colors.white54),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: product.image.isNotEmpty
              ? Image.network(product.image, width: 60, height: 60, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.fastfood, color: Colors.white54))
              : const CircleAvatar(radius: 30, backgroundColor: Colors.white12, child: Icon(Icons.fastfood, color: AppTheme.emeraldGreen)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(product.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              if (product.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(product.description, style: const TextStyle(color: Colors.white54, fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text('Disponibilité : ', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  Switch(
                    value: product.isAvailable,
                    activeThumbColor: AppTheme.emeraldGreen,
                    onChanged: (val) => _toggleProductAvailability(product, val),
                  ),
                  if (!product.isAvailable)
                    const Text('RUPTURE', style: TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                ],
              ),
              if (menuBadges.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: menuBadges),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  "${product.priceHT.toStringAsFixed(2)} € HT",
                  style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                Text(
                  "TVA ${product.vatRate}%",
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(width: 12),
            IconButton(
              icon: Icon(
                product.isFeatured ? Icons.star_rounded : Icons.star_border_rounded,
                color: product.isFeatured ? Colors.amberAccent : Colors.white54,
                size: 22,
              ),
              tooltip: product.isFeatured ? 'Retirer de À la une' : 'Mettre en avant (À la une)',
              onPressed: () => _toggleFeatured(product),
            ),
            if (categoryProducts.length > 1) ...[
              IconButton(
                icon: const Icon(Icons.arrow_upward, size: 18),
                color: canMoveUp ? Colors.white70 : Colors.white24,
                tooltip: 'Monter',
                onPressed: canMoveUp ? () => _moveProduct(categoryProducts, productIndex, productIndex - 1) : null,
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 18),
                color: canMoveDown ? Colors.white70 : Colors.white24,
                tooltip: 'Descendre',
                onPressed: canMoveDown ? () => _moveProduct(categoryProducts, productIndex, productIndex + 1) : null,
              ),
            ],
            IconButton(
              icon: const Icon(Icons.copy, color: Colors.amber),
              tooltip: 'Dupliquer',
              onPressed: () => _duplicateProduct(context, product, categoryProducts),
            ),
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.blueAccent),
              tooltip: 'Éditer',
              onPressed: () => _showEditProductDialog(context, product, productsByCategory),
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.redAccent),
              tooltip: 'Supprimer',
              onPressed: () => _confirmDeleteProduct(context, product),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReorderCategoriesDialog extends StatefulWidget {
  final List<String> initialCategories;
  final bool hasCustomOrder;
  final Future<void> Function(List<String>) onSave;

  const _ReorderCategoriesDialog({
    required this.initialCategories,
    required this.hasCustomOrder,
    required this.onSave,
  });

  @override
  State<_ReorderCategoriesDialog> createState() => _ReorderCategoriesDialogState();
}

class _ReorderCategoriesDialogState extends State<_ReorderCategoriesDialog> {
  late List<String> _orderedCategories;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _orderedCategories = List<String>.from(widget.initialCategories);
  }

  void _move(int fromIndex, int toIndex) {
    if (toIndex < 0 || toIndex >= _orderedCategories.length || fromIndex == toIndex) return;
    setState(() {
      final item = _orderedCategories.removeAt(fromIndex);
      _orderedCategories.insert(toIndex, item);
    });
  }

  Future<void> _save(List<String> orderToSave, String successMessage) async {
    setState(() => _isSaving = true);
    try {
      await widget.onSave(orderToSave);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage, style: const TextStyle(color: Colors.white)),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: BoxConstraints(maxWidth: 500, maxHeight: screenSize.height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Ordre des catégories',
                      style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Glissez-déposez ou utilisez les flèches pour définir l\'ordre d\'apparition dans l\'application.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.transparent,
                    elevation: 6,
                    shadowColor: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                    child: child,
                  ),
                  onReorder: (oldIndex, newIndex) {
                    setState(() {
                      if (newIndex > oldIndex) newIndex -= 1;
                      final item = _orderedCategories.removeAt(oldIndex);
                      _orderedCategories.insert(newIndex, item);
                    });
                  },
                  itemCount: _orderedCategories.length,
                  itemBuilder: (context, index) {
                    final cat = _orderedCategories[index];
                    return Card(
                      key: ValueKey(cat),
                      color: AppTheme.darkBackground,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Colors.white12),
                      ),
                      child: ListTile(
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ReorderableDragStartListener(
                              index: index,
                              child: const MouseRegion(
                                cursor: SystemMouseCursors.grab,
                                child: Icon(Icons.drag_handle, color: Colors.white54),
                              ),
                            ),
                            const SizedBox(width: 8),
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: AppTheme.emeraldGreen.withValues(alpha: 0.2),
                              child: Text(
                                '${index + 1}',
                                style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        title: Text(cat, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward, size: 18),
                              color: index > 0 ? Colors.white70 : Colors.white24,
                              onPressed: index > 0 && !_isSaving ? () => _move(index, index - 1) : null,
                            ),
                            IconButton(
                              icon: const Icon(Icons.arrow_downward, size: 18),
                              color: index < _orderedCategories.length - 1 ? Colors.white70 : Colors.white24,
                              onPressed: index < _orderedCategories.length - 1 && !_isSaving ? () => _move(index, index + 1) : null,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (widget.hasCustomOrder)
                    TextButton(
                      onPressed: _isSaving ? null : () => _save(const [], 'Ordre global réappliqué'),
                      child: const Text('Réinitialiser (ordre global)', style: TextStyle(color: Colors.orangeAccent)),
                    ),
                  TextButton(
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
                  ),
                  ElevatedButton(
                    onPressed: _isSaving ? null : () => _save(_orderedCategories, 'Ordre des catégories enregistré'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
                    child: _isSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Enregistrer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductDialog extends StatefulWidget {
  final RestaurantModel restaurant;
  final ProductModel? product;
  final Map<String, List<ProductModel>> productsByCategory;
  const _ProductDialog({
    required this.restaurant,
    this.product,
    this.productsByCategory = const {},
  });

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _nameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _imgCtrl = TextEditingController();
  final _badgeTextCtrl = TextEditingController();

  String? _selectedCategoryName;
  double _currentVat = 2.1;
  bool _isLoading = false;
  String _badgeColorHex = '#10B981';
  bool _isFeatured = false;

  List<ProductModifierGroup> _modifierGroups = [];
  final Map<String, bool> _menuEnabled = {};
  final Map<String, TextEditingController> _menuCustomPriceCtrls = {};
  bool _menuOnly = false;

  @override
  void initState() {
    super.initState();
    if (widget.product != null) {
      _nameCtrl.text = widget.product!.name;
      _priceCtrl.text = widget.product!.priceHT.toString();
      _descCtrl.text = widget.product!.description;
      _imgCtrl.text = widget.product!.image;
      _badgeTextCtrl.text = widget.product!.badgeText;
      _badgeColorHex = widget.product!.badgeColorHex.trim().isNotEmpty
          ? ProductBadgeHelper.normalizeColorHex(widget.product!.badgeColorHex)
          : '#10B981';
      _isFeatured = widget.product!.isFeatured;
      _selectedCategoryName = widget.product!.category;
      _currentVat = widget.product!.vatRate;
      _modifierGroups = List.from(widget.product!.modifierGroups);
      _menuOnly = widget.product!.menuOnly;
    }
    for (final mt in widget.restaurant.menuTypes) {
      ProductMenuOptionConfig? existing;
      if (widget.product != null) {
        for (final c in widget.product!.menuConfigs) {
          if (c.menuTypeId == mt.id) {
            existing = c;
            break;
          }
        }
      }
      _menuEnabled[mt.id] = existing?.enabled ?? false;
      final cp = existing?.customMenuPriceTTC;
      _menuCustomPriceCtrls[mt.id] = TextEditingController(
        text: (cp != null && cp > 0) ? cp.toStringAsFixed(2) : '',
      );
    }
    _priceCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _badgeTextCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _descCtrl.dispose();
    _imgCtrl.dispose();
    _badgeTextCtrl.dispose();
    for (final c in _menuCustomPriceCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.isEmpty || _priceCtrl.text.isEmpty || _selectedCategoryName == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veuillez remplir le nom, le prix et la catégorie')));
      return;
    }

    setState(() => _isLoading = true);
    try {
      final docRef = widget.product != null 
        ? FirebaseFirestore.instance.collection('products').doc(widget.product!.id)
        : FirebaseFirestore.instance.collection('products').doc();

      final bool keepingSameCategory =
          widget.product != null && widget.product!.category == _selectedCategoryName!;
      final int? resolvedSortOrder = keepingSameCategory
          ? widget.product!.sortOrder
          : MenuOrderHelper.nextSortOrderForCategory(
              widget.productsByCategory[_selectedCategoryName!] ?? const [],
            );

      final List<ProductMenuOptionConfig> builtMenuConfigs = [];
      for (final mt in widget.restaurant.menuTypes) {
        if (_menuEnabled[mt.id] == true) {
          final rawCustom = _menuCustomPriceCtrls[mt.id]?.text.trim().replaceAll(',', '.') ?? '';
          final parsedCustom = rawCustom.isNotEmpty ? double.tryParse(rawCustom) : null;
          builtMenuConfigs.add(
            ProductMenuOptionConfig(
              menuTypeId: mt.id,
              enabled: true,
              customMenuPriceTTC: (parsedCustom != null && parsedCustom > 0) ? parsedCustom : null,
            ),
          );
        }
      }

      final trimmedBadge = _badgeTextCtrl.text.trim();
      final resolvedBadgeColor = trimmedBadge.isNotEmpty
          ? ProductBadgeHelper.normalizeColorHex(_badgeColorHex)
          : '';
      final resolvedBadgeTextColor = trimmedBadge.isNotEmpty
          ? (ProductBadgeHelper.useDarkTextForHex(resolvedBadgeColor)
              ? '#111827'
              : '#FFFFFF')
          : '';

      final newProduct = ProductModel(
        id: docRef.id,
        restaurantId: widget.restaurant.id,
        restaurantName: widget.restaurant.name,
        category: _selectedCategoryName!,
        name: _nameCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        image: _imgCtrl.text.trim(),
        priceHT: double.tryParse(_priceCtrl.text.replaceAll(',', '.')) ?? 0.0,
        vatRate: _currentVat,
        badgeText: trimmedBadge,
        badgeColorHex: resolvedBadgeColor,
        badgeTextColorHex: resolvedBadgeTextColor,
        isFeatured: _isFeatured,
        featuredOrder: _isFeatured ? widget.product?.featuredOrder : null,
        isAvailable: widget.product?.isAvailable ?? true,
        linkedInventoryItemId: widget.product?.linkedInventoryItemId,
        modifierGroups: _modifierGroups,
        menuConfigs: builtMenuConfigs,
        menuOnly: builtMenuConfigs.isNotEmpty && _menuOnly,
        sortOrder: resolvedSortOrder,
      );

      await docRef.set(newProduct.toJson());
      if (_modifierGroups.isNotEmpty || builtMenuConfigs.isNotEmpty) {
        await InventorySyncService.syncRestaurantOptionsToInventory(
          restaurantId: widget.restaurant.id,
          restaurantName: widget.restaurant.name,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _addOptionGroup() {
    setState(() {
      _modifierGroups.add(ProductModifierGroup(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: 'Nouveau Groupe',
        minSelections: 1,
        maxSelections: 1,
        options: [],
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isMobile = screenSize.width < 768;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 800,
            maxHeight: screenSize.height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.product == null ? 'Nouveau Plat' : 'Modifier ${widget.product!.name}',
                      style: TextStyle(color: Colors.white, fontSize: isMobile ? 18 : 22, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: isMobile
                    ? SingleChildScrollView(
                        child: Column(
                          children: [
                            _buildGeneralInfoSection(),
                            const Divider(color: Colors.white24, height: 32),
                            _buildModifierGroupsSection(),
                          ],
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 1,
                            child: SingleChildScrollView(
                              child: _buildGeneralInfoSection(),
                            ),
                          ),
                          const SizedBox(width: 24),
                          const VerticalDivider(color: Colors.white24, width: 1),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 1,
                            child: _buildModifierGroupsSection(),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
                  ),
                  const SizedBox(width: 16),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      padding: EdgeInsets.symmetric(horizontal: isMobile ? 20 : 32, vertical: 14),
                    ),
                    child: _isLoading 
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGeneralInfoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Informations Générales', style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        _buildField('Nom du plat', _nameCtrl),
        _buildField('Description', _descCtrl, maxLines: 3),
        OvhImageUploadField(
          label: 'Photo du Plat (Hébergement OVH)',
          controller: _imgCtrl,
          folder: 'dishes',
        ),
        const SizedBox(height: 16),
        _buildField('Prix HT', _priceCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        const SizedBox(height: 16),
        StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('categories').orderBy('order').snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const CircularProgressIndicator();
            final cats = snapshot.data!.docs.map((d) => CategoryModel.fromJson(d.data() as Map<String, dynamic>)).toList();
            
            return DropdownButtonFormField<String>(
              initialValue: cats.any((c) => c.name == _selectedCategoryName) ? _selectedCategoryName : null,
              dropdownColor: AppTheme.darkBackground,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Catégorie',
                labelStyle: TextStyle(color: Colors.white54),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              ),
              items: cats.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name))).toList(),
              onChanged: (val) {
                if (val != null) {
                  final selectedCat = cats.firstWhere((c) => c.name == val);
                  setState(() {
                    _selectedCategoryName = val;
                    _currentVat = selectedCat.defaultVatRate;
                  });
                }
              },
            );
          }
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text('TVA Appliquée : ', style: TextStyle(color: Colors.white70)),
            Text('$_currentVat %', style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 18)),
          ],
        ),
        const SizedBox(height: 18),
        _buildBadgeAndFeaturedSection(),
        const SizedBox(height: 18),
        _buildMenuFormulasSection(),
      ],
    );
  }

  Widget _buildBadgeAndFeaturedSection() {
    final previewText = _badgeTextCtrl.text.trim();
    final bgColor = Color(ProductBadgeHelper.parseHexColorInt(_badgeColorHex));
    final fgColor = ProductBadgeHelper.useDarkTextForHex(_badgeColorHex)
        ? const Color(0xFF111827)
        : Colors.white;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.label_outline, color: AppTheme.emeraldGreen, size: 17),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Badge manuel & Mise en avant',
                  style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _badgeTextCtrl,
            maxLength: 24,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Texte du badge (vide = aucun badge)',
              hintText: 'Ex : Nouveau, Épicé, Fait maison...',
              hintStyle: const TextStyle(color: Colors.white30),
              labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
              counterStyle: const TextStyle(color: Colors.white38, fontSize: 10.5),
              enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
              focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              suffixIcon: previewText.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                      tooltip: 'Retirer le badge',
                      onPressed: () => setState(() => _badgeTextCtrl.clear()),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          const Text('Couleur du badge', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ProductBadgeHelper.presetColors.map((hex) {
              final selected =
                  ProductBadgeHelper.normalizeColorHex(_badgeColorHex) == hex;
              final swatchColor = Color(ProductBadgeHelper.parseHexColorInt(hex));
              return InkWell(
                onTap: () => setState(() => _badgeColorHex = hex),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: swatchColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? Colors.white : Colors.white24,
                      width: selected ? 2.5 : 1,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check,
                          size: 16,
                          color: ProductBadgeHelper.useDarkTextForHex(hex)
                              ? Colors.black87
                              : Colors.white,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
          if (previewText.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('Aperçu : ', style: TextStyle(color: Colors.white54, fontSize: 12)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    previewText,
                    style: TextStyle(color: fgColor, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
          const Divider(color: Colors.white12, height: 18),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            activeThumbColor: Colors.amberAccent,
            value: _isFeatured,
            onChanged: (val) => setState(() => _isFeatured = val),
            title: const Row(
              children: [
                Icon(Icons.star_rounded, color: Colors.amberAccent, size: 18),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Mettre en avant (« À la une »)',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            subtitle: const Text(
              'Affiche cet article dans la section manuelle « À la une » de l’accueil et du restaurant.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuFormulasSection() {
    final menuTypes = widget.restaurant.menuTypes;
    final priceHT = double.tryParse(_priceCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final baseTTC = MenuTypeModel.round2(priceHT * (1 + _currentVat / 100));
    final hasAnyMenuEnabled = _menuEnabled.values.any((v) => v);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amberAccent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.restaurant_menu, color: Colors.amberAccent, size: 17),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Déclinaisons en Menu (optionnel)',
                  style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (menuTypes.isEmpty)
            const Text(
              'Aucun type de menu créé pour ce restaurant. Utilisez le bouton « Types de menus » dans l’onglet Menu pour en créer.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            )
          else
            ...menuTypes.map((mt) {
              final enabled = _menuEnabled[mt.id] ?? false;
              final autoTTC = mt.computeMenuPriceTTC(baseTTC);
              return Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: enabled ? AppTheme.emeraldGreen.withValues(alpha: 0.45) : Colors.white12,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          value: enabled,
                          activeColor: AppTheme.emeraldGreen,
                          onChanged: (val) => setState(() {
                            _menuEnabled[mt.id] = val ?? false;
                            if (!_menuEnabled.values.any((v) => v)) {
                              _menuOnly = false;
                            }
                          }),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(mt.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                              Text(
                                'Prix auto TTC : ${autoTTC.toStringAsFixed(2).replaceAll('.', ',')} €',
                                style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (enabled) ...[
                      const SizedBox(height: 6),
                      TextField(
                        controller: _menuCustomPriceCtrls[mt.id],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: 'Prix réel du menu TTC (€) — laisser vide pour prix auto',
                          hintText: autoTTC.toStringAsFixed(2),
                          hintStyle: const TextStyle(color: Colors.white30),
                          labelStyle: const TextStyle(color: Colors.white60, fontSize: 11.5),
                          enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                          focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
          if (hasAnyMenuEnabled) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: Colors.deepPurpleAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _menuOnly
                      ? Colors.deepPurpleAccent.withValues(alpha: 0.7)
                      : Colors.white24,
                ),
              ),
              child: SwitchListTile(
                dense: true,
                activeThumbColor: Colors.deepPurpleAccent,
                value: _menuOnly,
                onChanged: (val) => setState(() => _menuOnly = val),
                title: const Text(
                  'Vendu uniquement en menu (désactiver « Seul / à la carte »)',
                  style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Dans l’app client, ce produit apparaîtra directement en format menu sans l’option « Seul (à la carte) ».',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModifierGroupsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Groupes d\'Options', style: TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold)),
            TextButton.icon(
              onPressed: _addOptionGroup,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ajouter groupe'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_modifierGroups.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24.0),
            child: Center(child: Text("Aucune option configurée. (ex: Choix de sauce, taille...)", style: TextStyle(color: Colors.white38))),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _modifierGroups.length,
            itemBuilder: (context, index) {
              final group = _modifierGroups[index];
              return Card(
                color: Colors.white.withValues(alpha: 0.05),
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: group.name,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(labelText: 'Nom du groupe (ex: Sauces)', labelStyle: TextStyle(color: Colors.white54)),
                              onChanged: (v) => group.name = v,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.redAccent),
                            onPressed: () => setState(() => _modifierGroups.removeAt(index)),
                          )
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: group.minSelections.toString(),
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(labelText: 'Min Sélections', labelStyle: TextStyle(color: Colors.white54)),
                              onChanged: (v) => group.minSelections = int.tryParse(v) ?? 1,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: TextFormField(
                              initialValue: group.maxSelections.toString(),
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(labelText: 'Max Sélections', labelStyle: TextStyle(color: Colors.white54)),
                              onChanged: (v) => group.maxSelections = int.tryParse(v) ?? 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Align(alignment: Alignment.centerLeft, child: Text('Options:', style: TextStyle(color: Colors.white70))),
                      ...group.options.asMap().entries.map((entry) {
                        int optIdx = entry.key;
                        var opt = entry.value;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  initialValue: opt.name,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: const InputDecoration(hintText: 'Nom (ex: Ketchup)'),
                                  onChanged: (v) => opt.name = v,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 80,
                                child: TextFormField(
                                  initialValue: opt.extraPrice.toString(),
                                  keyboardType: TextInputType.number,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: const InputDecoration(hintText: 'Prix+'),
                                  onChanged: (v) => opt.extraPrice = double.tryParse(v) ?? 0.0,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 16, color: Colors.redAccent),
                                onPressed: () => setState(() => group.options.removeAt(optIdx)),
                              )
                            ],
                          ),
                        );
                      }),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () {
                            setState(() {
                              group.options.add(ProductModifierOption(
                                id: DateTime.now().millisecondsSinceEpoch.toString(),
                                name: 'Option',
                              ));
                            });
                          },
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Ajouter Option', style: TextStyle(fontSize: 12)),
                        ),
                      )
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildField(String label, TextEditingController ctrl, {int maxLines = 1, TextInputType? keyboardType}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: TextField(
        controller: ctrl,
        maxLines: maxLines,
        keyboardType: keyboardType,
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
