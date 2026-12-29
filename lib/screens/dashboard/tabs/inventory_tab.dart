import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/inventory_sync_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

enum _InventoryStockFilter { all, inStock, outOfStock }

enum _InventoryViewMode { optionsAndMenus, dishes }

class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> {
  String? _selectedRestaurantId;
  String _searchQuery = '';
  String? _selectedTag;
  bool _isBulkUpdating = false;
  _InventoryStockFilter _filter = _InventoryStockFilter.all;
  _InventoryViewMode _viewMode = _InventoryViewMode.optionsAndMenus;
  final Set<String> _busyItemIds = {};
  bool _isSyncingAll = false;

  void _showAddInventoryItemDialog(
    BuildContext context,
    String restaurantId,
    String? restaurantName,
  ) {
    showDialog(
      context: context,
      builder: (_) => _AddInventoryItemDialog(
        restaurantId: restaurantId,
        restaurantName: restaurantName,
      ),
    );
  }

  Future<void> _toggleItem(
    InventoryItemModel item,
    String restaurantId,
    String? restaurantName,
    bool newValue,
  ) async {
    setState(() => _busyItemIds.add(item.id));
    try {
      final res = await InventorySyncService.setItemAvailability(
        restaurantId: restaurantId,
        restaurantName: restaurantName,
        itemId: item.id,
        itemName: item.name,
        isAvailable: newValue,
      );
      if (!mounted) return;
      final stateLabel = newValue ? 'En stock' : 'Rupture';
      final details = res.totalUpdated > 0
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat, ${res.productsUpdated} plat(s) synchronisés'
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
        SnackBar(
          content: Text('Erreur de mise à jour : $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(item.id));
    }
  }

  Future<void> _confirmAndDeleteItem(
    InventoryItemModel item,
    String restaurantId,
    String? restaurantName,
  ) async {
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
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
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
        restaurantId: restaurantId,
        restaurantName: restaurantName,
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

  Future<void> _runGlobalSync(BuildContext context) async {
    if (_isSyncingAll) return;
    setState(() => _isSyncingAll = true);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen)),
    );

    int totalCreated = 0;
    int totalMerged = 0;
    int totalMenuOpts = 0;
    int totalProductOpts = 0;
    int totalDirectProducts = 0;

    try {
      final restaurants = await FirebaseFirestore.instance.collection('restaurants').get();
      for (final rDoc in restaurants.docs) {
        final rName = rDoc.data()['name']?.toString();
        final summary = await InventorySyncService.syncRestaurantOptionsToInventory(
          restaurantId: rDoc.id,
          restaurantName: rName,
        );
        totalCreated += summary.createdItems;
        totalMerged += summary.mergedDuplicates;
        totalMenuOpts += summary.linkedMenuOptions;
        totalProductOpts += summary.linkedProductOptions;
        totalDirectProducts += summary.linkedDirectProducts;
      }
      if (!context.mounted) return;
      Navigator.pop(context);
      final extraParts = <String>[
        if (totalMerged > 0) '$totalMerged doublon(s) fusionné(s)',
        if (totalDirectProducts > 0) '$totalDirectProducts plat(s) direct(s) relié(s)',
      ];
      final extraText = extraParts.isEmpty ? '' : ' • ${extraParts.join(', ')}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synchronisation terminée : $totalCreated article(s) créé(s), $totalMenuOpts option(s) menu et $totalProductOpts option(s) plat reliées$extraText.',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur : $e', style: const TextStyle(color: Colors.white)),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

        return Padding(
          padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('restaurants').snapshots(),
            builder: (context, restoSnap) {
              if (restoSnap.hasError) {
                return Text('Erreur: ${restoSnap.error}', style: const TextStyle(color: Colors.redAccent));
              }
              if (restoSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
              }

              final restaurants = restoSnap.data?.docs ?? const [];
              if (restaurants.isEmpty) {
                return const Center(
                  child: Text('Aucun restaurant trouvé', style: TextStyle(color: Colors.white54)),
                );
              }

              final hasSelected = _selectedRestaurantId != null &&
                  restaurants.any((d) => d.id == _selectedRestaurantId);
              final activeRestaurantId = hasSelected
                  ? _selectedRestaurantId!
                  : restaurants.first.id;
              if (!hasSelected) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _selectedRestaurantId = restaurants.first.id);
                });
              }

              final selectedDoc = restaurants.firstWhere((d) => d.id == activeRestaurantId);
              final rawRestoData = Map<String, dynamic>.from(selectedDoc.data() as Map);
              rawRestoData['id'] = selectedDoc.id;
              final selectedResto = RestaurantModel.fromJson(rawRestoData);
              final queryKeys = InventorySyncService.restaurantKeys(
                selectedResto.id,
                selectedResto.name,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Inventaire Global',
                        style: TextStyle(
                          fontSize: isMobile ? 22 : 32,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => _showAddInventoryItemDialog(
                              context,
                              selectedResto.id,
                              selectedResto.name,
                            ),
                            icon: const Icon(Icons.add, size: 18),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.emeraldGreen,
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: 12),
                            ),
                            label: Text(isMobile ? 'Ajouter' : 'Nouvel Article'),
                          ),
                          ElevatedButton.icon(
                            onPressed: _isSyncingAll ? null : () => _runGlobalSync(context),
                            icon: const Icon(Icons.sync, size: 18),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: 12),
                            ),
                            label: Text(isMobile ? 'Sync' : 'Synchroniser Menus & Plats'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: activeRestaurantId,
                        dropdownColor: AppTheme.darkBackground,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        icon: const Icon(Icons.arrow_drop_down, color: AppTheme.emeraldGreen),
                        isExpanded: true,
                        items: restaurants.map((doc) {
                          final data = doc.data() as Map<String, dynamic>;
                          return DropdownMenuItem<String>(
                            value: doc.id,
                            child: Text(data['name']?.toString() ?? 'Restaurant Inconnu'),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedRestaurantId = val;
                              _selectedTag = null;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _viewModeChip(
                        _InventoryViewMode.optionsAndMenus,
                        'Options & Menus',
                        Icons.tune,
                      ),
                      _viewModeChip(
                        _InventoryViewMode.dishes,
                        'Plats de la carte',
                        Icons.fastfood_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: isMobile ? double.infinity : 300,
                        child: TextField(
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, color: Colors.white54, size: 18),
                            hintText: _viewMode == _InventoryViewMode.dishes
                                ? 'Rechercher un plat, catégorie ou tag (ex : saumon, viande hachée)...'
                                : 'Rechercher un article (ex: Coca, Frites...)',
                            hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                            enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                            focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                        ),
                      ),
                      _filterChip(_InventoryStockFilter.all, 'Tous'),
                      _filterChip(_InventoryStockFilter.inStock, 'En stock'),
                      _filterChip(_InventoryStockFilter.outOfStock, 'Rupture'),
                    ],
                  ),
                  const SizedBox(height: 18),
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

                        if (_viewMode == _InventoryViewMode.dishes) {
                          return _buildDishesView(
                            selectedResto,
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
                                  child: Text('Aucun article en inventaire pour ce restaurant.', style: TextStyle(color: Colors.white70, fontSize: 18)),
                                ),
                              );
                            }

                            final items = snapshot.data!.docs.map((doc) {
                              final data = Map<String, dynamic>.from(doc.data() as Map);
                              data['id'] = doc.id;
                              return InventoryItemModel.fromJson(data);
                            }).where((item) {
                              if (_searchQuery.isNotEmpty &&
                                  !InventorySyncHelper.normalizeName(item.name)
                                      .contains(InventorySyncHelper.normalizeName(_searchQuery))) {
                                return false;
                              }
                              return switch (_filter) {
                                _InventoryStockFilter.inStock => item.isAvailable,
                                _InventoryStockFilter.outOfStock => !item.isAvailable,
                                _InventoryStockFilter.all => true,
                              };
                            }).toList()
                              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

                            if (items.isEmpty) {
                              return const GlassContainer(
                                padding: EdgeInsets.all(24),
                                child: Center(
                                  child: Text('Aucun article ne correspond aux filtres.', style: TextStyle(color: Colors.white60, fontSize: 15)),
                                ),
                              );
                            }

                            return GridView.builder(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 280,
                                mainAxisExtent: 175,
                                crossAxisSpacing: 16,
                                mainAxisSpacing: 16,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final item = items[index];
                                final isBusy = _busyItemIds.contains(item.id);
                                final menuCount = InventorySyncHelper.countMenuTypesUsingItem(
                                  selectedResto.menuTypes,
                                  inventoryItemId: item.id,
                                  inventoryItemName: item.name,
                                );
                                final productCount = InventorySyncHelper.countProductsUsingItem(
                                  allProducts,
                                  inventoryItemId: item.id,
                                  inventoryItemName: item.name,
                                );
                                final usageParts = <String>[
                                  if (menuCount > 0) '$menuCount menu(s)',
                                  if (productCount > 0) '$productCount plat(s)',
                                ];

                                return GlassContainer(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.name,
                                              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            onPressed: isBusy
                                                ? null
                                                : () => _confirmAndDeleteItem(
                                                      item,
                                                      selectedResto.id,
                                                      selectedResto.name,
                                                    ),
                                          ),
                                        ],
                                      ),
                                      if (usageParts.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.amberAccent.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            usageParts.join(' • '),
                                            style: const TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            item.isAvailable ? 'En Stock' : 'Rupture',
                                            style: TextStyle(
                                              color: item.isAvailable ? AppTheme.emeraldGreen : Colors.redAccent,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          isBusy
                                              ? const SizedBox(
                                                  width: 22,
                                                  height: 22,
                                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen),
                                                )
                                              : Switch(
                                                  value: item.isAvailable,
                                                  activeThumbColor: AppTheme.emeraldGreen,
                                                  onChanged: (val) => _toggleItem(
                                                    item,
                                                    selectedResto.id,
                                                    selectedResto.name,
                                                    val,
                                                  ),
                                                ),
                                        ],
                                      ),
                                    ],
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
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _toggleProduct(
    RestaurantModel resto,
    ProductModel product,
    bool newValue,
  ) async {
    final busyKey = 'prod:${product.id}';
    setState(() => _busyItemIds.add(busyKey));
    try {
      final res = await InventorySyncService.setProductAvailability(
        restaurantId: resto.id,
        restaurantName: resto.name,
        product: product,
        isAvailable: newValue,
      );
      if (!mounted) return;
      final stateLabel = newValue ? 'En stock' : 'Rupture';
      final details = (res.menuOptionsUpdated > 0 || res.productOptionsUpdated > 0)
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat synchronisées'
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

  Future<void> _bulkToggleProducts(
    RestaurantModel resto,
    List<ProductModel> products,
    bool isAvailable,
  ) async {
    final targets = products.where((p) => p.isAvailable != isAvailable).toList();
    if (targets.isEmpty || _isBulkUpdating) return;

    if (targets.length > 1) {
      final actionLabel = isAvailable ? 'remettre en stock' : 'mettre en rupture';
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.darkBackground,
          title: Text(
            isAvailable ? 'Remettre en stock en masse ?' : 'Mettre en rupture en masse ?',
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            'Voulez-vous $actionLabel ${targets.length} plat(s)'
            '${_selectedTag != null ? ' avec le tag « $_selectedTag »' : ''} pour ${resto.name} ?',
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isAvailable ? AppTheme.emeraldGreen : Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isAvailable ? 'Remettre en stock' : 'Mettre en rupture'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    setState(() => _isBulkUpdating = true);
    try {
      final res = await InventorySyncService.setProductsAvailabilityBulk(
        restaurantId: resto.id,
        restaurantName: resto.name,
        products: targets,
        isAvailable: isAvailable,
      );
      if (!mounted) return;
      final stateLabel = isAvailable ? 'remis en stock' : 'mis en rupture';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${res.productsUpdated} plat(s) $stateLabel'
            '${(res.menuOptionsUpdated > 0 || res.productOptionsUpdated > 0) ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat synchronisées' : ''}',
          ),
          backgroundColor: isAvailable ? AppTheme.emeraldGreen : Colors.orangeAccent,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur mise à jour en masse : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _isBulkUpdating = false);
    }
  }

  Widget _buildDishesView(
    RestaurantModel resto,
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
          child: Text('Aucun plat configuré pour ce restaurant.', style: TextStyle(color: Colors.white60, fontSize: 16)),
        ),
      );
    }

    final tagSummaries = ProductTagHelper.summarizeTags(allProducts);
    final filtered = allProducts.where((p) {
      if (_selectedTag != null && !ProductTagHelper.productHasTag(p, _selectedTag!)) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty &&
          !ProductTagHelper.productMatchesSearch(p, _searchQuery)) {
        return false;
      }
      return switch (_filter) {
        _InventoryStockFilter.inStock => p.isAvailable,
        _InventoryStockFilter.outOfStock => !p.isAvailable,
        _InventoryStockFilter.all => true,
      };
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final hasActiveTagOrSearch =
        _searchQuery.trim().isNotEmpty || _selectedTag != null;
    final availCount = filtered.where((p) => p.isAvailable).length;
    final oosCount = filtered.length - availCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tagSummaries.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.sell_outlined, color: Colors.cyanAccent, size: 15),
              ...tagSummaries.map((s) {
                final isSelected = _selectedTag != null &&
                    ProductTagHelper.normalizeKey(_selectedTag!) ==
                        ProductTagHelper.normalizeKey(s.tag);
                final hasOos = s.outOfStockCount > 0;
                return ChoiceChip(
                  label: Text(
                    hasOos
                        ? '${s.tag} (${s.totalCount} • ${s.outOfStockCount} rupt.)'
                        : '${s.tag} (${s.totalCount})',
                  ),
                  selected: isSelected,
                  selectedColor: Colors.cyanAccent.withValues(alpha: 0.22),
                  backgroundColor: Colors.white.withValues(alpha: 0.06),
                  labelStyle: TextStyle(
                    color: isSelected
                        ? Colors.cyanAccent
                        : (hasOos ? Colors.orangeAccent : Colors.white70),
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 11.5,
                  ),
                  side: BorderSide(
                    color: isSelected
                        ? Colors.cyanAccent
                        : (hasOos
                            ? Colors.orangeAccent.withValues(alpha: 0.5)
                            : Colors.white24),
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() {
                    _selectedTag = isSelected ? null : s.tag;
                  }),
                );
              }),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (hasActiveTagOrSearch && filtered.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.cyanAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.35)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${filtered.length} plat(s) trouvé(s)'
                  '${_selectedTag != null ? ' • Tag « $_selectedTag »' : ''}'
                  ' • $availCount en stock, $oosCount en rupture',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (availCount > 0)
                      ElevatedButton.icon(
                        onPressed: _isBulkUpdating
                            ? null
                            : () => _bulkToggleProducts(resto, filtered, false),
                        icon: const Icon(Icons.block, size: 16),
                        label: Text('Mettre en rupture ($availCount)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    if (oosCount > 0)
                      ElevatedButton.icon(
                        onPressed: _isBulkUpdating
                            ? null
                            : () => _bulkToggleProducts(resto, filtered, true),
                        icon: const Icon(Icons.check_circle_outline, size: 16),
                        label: Text('Remettre en stock ($oosCount)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Expanded(
          child: filtered.isEmpty
              ? const GlassContainer(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'Aucun plat ne correspond aux filtres.',
                      style: TextStyle(color: Colors.white60, fontSize: 15),
                    ),
                  ),
                )
              : ListView.separated(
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
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      product.category,
                                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                                    ),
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
                                    ...product.tags.map((tag) {
                                      final isTagSelected = _selectedTag != null &&
                                          ProductTagHelper.normalizeKey(_selectedTag!) ==
                                              ProductTagHelper.normalizeKey(tag);
                                      return InkWell(
                                        onTap: () => setState(() {
                                          _selectedTag = isTagSelected ? null : tag;
                                        }),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: Colors.cyanAccent.withValues(alpha: isTagSelected ? 0.25 : 0.1),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.cyanAccent.withValues(alpha: isTagSelected ? 0.85 : 0.4),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.sell_outlined, color: Colors.cyanAccent, size: 10.5),
                                              const SizedBox(width: 3),
                                              Text(
                                                tag,
                                                style: const TextStyle(
                                                  color: Colors.cyanAccent,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (!isMobile) ...[
                            Text(
                              product.isAvailable ? 'En Stock' : 'Rupture',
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
                                  onChanged: (val) => _toggleProduct(resto, product, val),
                                ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _viewModeChip(_InventoryViewMode mode, String label, IconData icon) {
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
        fontSize: 13,
      ),
      side: BorderSide(color: selected ? AppTheme.emeraldGreen : Colors.white24),
      onSelected: (_) => setState(() => _viewMode = mode),
    );
  }

  Widget _filterChip(_InventoryStockFilter value, String label) {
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

class _AddInventoryItemDialog extends StatefulWidget {
  final String restaurantId;
  final String? restaurantName;
  const _AddInventoryItemDialog({required this.restaurantId, this.restaurantName});

  @override
  State<_AddInventoryItemDialog> createState() => _AddInventoryItemDialogState();
}

class _AddInventoryItemDialogState extends State<_AddInventoryItemDialog> {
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
      final newItem = InventoryItemModel(
        id: docRef.id,
        restaurantId: widget.restaurantId,
        name: cleanName,
        isAvailable: true,
      );
      await docRef.set(newItem.toJson());
      await InventorySyncService.syncRestaurantOptionsToInventory(
        restaurantId: widget.restaurantId,
        restaurantName: widget.restaurantName,
      );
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
      title: const Text('Nouvel Article', style: TextStyle(color: Colors.white)),
      content: TextField(
        controller: _nameCtrl,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          labelText: 'Nom de l\'article (ex: Coca Cola 33cl)',
          labelStyle: TextStyle(color: Colors.white54),
          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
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
}
