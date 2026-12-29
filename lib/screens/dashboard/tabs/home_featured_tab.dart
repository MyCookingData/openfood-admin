import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';

import '../../../services/home_featured_helper.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

class HomeFeaturedTab extends StatefulWidget {
  const HomeFeaturedTab({super.key});

  @override
  State<HomeFeaturedTab> createState() => _HomeFeaturedTabState();
}

class _HomeFeaturedTabState extends State<HomeFeaturedTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _restaurantsStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _productsStream;

  String _searchQuery = '';
  String? _selectedRestaurantId;
  HomeFeaturedCatalogFilter _catalogFilter = HomeFeaturedCatalogFilter.all;
  int _mobileSectionIndex = 0;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _restaurantsStream =
        FirebaseFirestore.instance.collection('restaurants').snapshots();
    _productsStream =
        FirebaseFirestore.instance.collection('products').snapshots();
    _searchCtrl.addListener(() {
      if (mounted) {
        setState(() => _searchQuery = _searchCtrl.text);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _addToHome(
    ProductModel product,
    List<ProductModel> currentHomeFeatured,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final nextOrder =
          ProductBadgeHelper.nextHomeFeaturedOrder(currentHomeFeatured);
      await FirebaseFirestore.instance
          .collection('products')
          .doc(product.id)
          .update({
        'isHomeFeatured': true,
        'homeFeaturedOrder': nextOrder,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '« ${product.name} » ajouté à l’accueil de l’application (#${nextOrder + 1}).',
            ),
            backgroundColor: AppTheme.emeraldGreen,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de l’ajout à l’accueil : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _removeFromHome(ProductModel product) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await FirebaseFirestore.instance
          .collection('products')
          .doc(product.id)
          .update({
        'isHomeFeatured': false,
        'homeFeaturedOrder': FieldValue.delete(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('« ${product.name} » retiré de l’accueil.'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors du retrait : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _saveHomeOrder(List<ProductModel> ordered) async {
    final orderMap = HomeFeaturedHelper.buildReorderOrderMap(ordered);
    if (orderMap.isEmpty) return;

    setState(() => _isBusy = true);
    try {
      final batch = FirebaseFirestore.instance.batch();
      final col = FirebaseFirestore.instance.collection('products');
      for (final entry in orderMap.entries) {
        batch.update(col.doc(entry.key), {'homeFeaturedOrder': entry.value});
      }
      await batch.commit();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur réordonnancement : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _onReorderHome(
    int oldIndex,
    int newIndex,
    List<ProductModel> currentOrdered,
  ) async {
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    if (oldIndex == newIndex) return;
    final updated = List<ProductModel>.from(currentOrdered);
    final moved = updated.removeAt(oldIndex);
    updated.insert(newIndex, moved);
    await _saveHomeOrder(updated);
  }

  Future<void> _moveHomeItem(
    List<ProductModel> currentOrdered,
    int fromIndex,
    int toIndex,
  ) async {
    if (toIndex < 0 || toIndex >= currentOrdered.length) return;
    final updated = List<ProductModel>.from(currentOrdered);
    final moved = updated.removeAt(fromIndex);
    updated.insert(toIndex, moved);
    await _saveHomeOrder(updated);
  }

  Future<void> _importRestaurantFeatured(
    List<ProductModel> restaurantFeatured,
  ) async {
    if (restaurantFeatured.isEmpty || _isBusy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text(
          'Importer les plats « À la une » des restaurants',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Voulez-vous copier les ${restaurantFeatured.length} plat(s) actuellement mis en avant par les restaurants dans la sélection de la page d’accueil de l’application ?\n\nLes deux listes resteront ensuite totalement indépendantes.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emeraldGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.download_done_rounded, size: 18),
            label: Text('Importer (${restaurantFeatured.length})'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isBusy = true);
    try {
      final sorted = ProductBadgeHelper.sortRestaurantFeaturedProducts(
        restaurantFeatured,
      );
      final batch = FirebaseFirestore.instance.batch();
      final col = FirebaseFirestore.instance.collection('products');
      for (var i = 0; i < sorted.length; i++) {
        batch.update(col.doc(sorted[i].id), {
          'isHomeFeatured': true,
          'homeFeaturedOrder': i,
        });
      }
      await batch.commit();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${sorted.length} plat(s) importés dans la sélection Accueil App.',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur import : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Widget _buildManualBadgePill(ProductModel product) {
    final bgColor = Color(ProductBadgeHelper.parseHexColorInt(
      product.badgeColorHex,
      fallback: 0xFF10B981,
    ));
    final fgColor = product.badgeTextColorHex.trim().isNotEmpty
        ? Color(ProductBadgeHelper.parseHexColorInt(
            product.badgeTextColorHex,
            fallback: 0xFFFFFFFF,
          ))
        : (ProductBadgeHelper.useDarkTextForHex(
            product.badgeColorHex.isNotEmpty
                ? product.badgeColorHex
                : '#10B981',
          )
            ? const Color(0xFF111827)
            : Colors.white);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        product.badgeText.trim(),
        style: TextStyle(
          color: fgColor,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildProductThumbnail(ProductModel product, {double size = 48}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: product.image.trim().isNotEmpty
          ? Image.network(
              product.image.trim(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: size,
                height: size,
                color: Colors.white10,
                child: const Icon(Icons.fastfood, color: Colors.white38, size: 22),
              ),
            )
          : Container(
              width: size,
              height: size,
              color: Colors.white10,
              child: const Icon(Icons.fastfood, color: AppTheme.emeraldGreen, size: 22),
            ),
    );
  }

  Widget _buildKpiBadge({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 15),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader({
    required bool isMobile,
    required List<ProductModel> homeFeatured,
    required List<ProductModel> restaurantFeatured,
    required Set<String> hiddenRestaurantIds,
  }) {
    final visibleCount = homeFeatured
        .where((p) =>
            HomeFeaturedHelper.isEffectivelyVisibleOnHome(p, hiddenRestaurantIds))
        .length;
    final maskedCount = homeFeatured.length - visibleCount;

    return Column(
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
                  'À la une (Accueil App)',
                  style: TextStyle(
                    fontSize: isMobile ? 22 : 30,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Sélection exclusive à l’administrateur pour la page d’accueil mobile. Chaque restaurateur gère uniquement la section « À la une » de son propre restaurant.',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ],
            ),
            if (homeFeatured.isEmpty && restaurantFeatured.isNotEmpty)
              ElevatedButton.icon(
                onPressed: _isBusy
                    ? null
                    : () => _importRestaurantFeatured(restaurantFeatured),
                icon: const Icon(Icons.download_rounded, size: 18),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amberAccent.withValues(alpha: 0.2),
                  foregroundColor: Colors.amberAccent,
                  side: const BorderSide(color: Colors.amberAccent),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                ),
                label: Text(
                  'Importer les ${restaurantFeatured.length} plats À la une des restaurants',
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildKpiBadge(
              icon: Icons.home_rounded,
              label: '${homeFeatured.length} en accueil',
              color: AppTheme.emeraldGreen,
            ),
            _buildKpiBadge(
              icon: Icons.visibility_rounded,
              label: '$visibleCount visibles sur l’app',
              color: Colors.lightBlueAccent,
            ),
            if (maskedCount > 0)
              _buildKpiBadge(
                icon: Icons.warning_amber_rounded,
                label: '$maskedCount masqués (rupture / resto caché)',
                color: Colors.orangeAccent,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildHomeSelectionPanel({
    required List<ProductModel> homeFeatured,
    required Map<String, String> restaurantNamesById,
    required Map<String, List<MenuTypeModel>> menuTypesByRestoId,
    required Set<String> hiddenRestaurantIds,
  }) {
    return GlassContainer(
      padding: const EdgeInsets.all(14),
      opacity: 0.08,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.reorder_rounded,
                  color: AppTheme.emeraldGreen, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Sélection Accueil — ordre d’affichage',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (_isBusy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.emeraldGreen,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Glissez-déposez (ou utilisez les flèches) pour définir l’ordre dans le carrousel « À la une » de la page d’accueil mobile.',
            style: TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: homeFeatured.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.home_outlined,
                              color: Colors.white24, size: 42),
                          SizedBox(height: 10),
                          Text(
                            'Aucun plat sélectionné pour l’accueil.',
                            style: TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Ajoutez des plats depuis le catalogue à droite (ou importez la sélection actuelle des restaurants).',
                            style:
                                TextStyle(color: Colors.white54, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: homeFeatured.length,
                    onReorder: (oldIndex, newIndex) =>
                        _onReorderHome(oldIndex, newIndex, homeFeatured),
                    itemBuilder: (context, index) {
                      final product = homeFeatured[index];
                      final restoName = restaurantNamesById[product.restaurantId] ??
                          (product.restaurantName?.trim().isNotEmpty == true
                              ? product.restaurantName!.trim()
                              : product.restaurantId);
                      final menuTypes =
                          menuTypesByRestoId[product.restaurantId] ?? const [];
                      final displayPriceTTC =
                          ProductMenuHelper.resolveDisplayPriceTTC(
                              product, menuTypes);
                      final isHiddenResto =
                          hiddenRestaurantIds.contains(product.restaurantId);
                      final isOutOfStock = !product.isAvailable;

                      return Container(
                        key: ValueKey('home_feat_${product.id}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: (isOutOfStock || isHiddenResto)
                                ? Colors.orangeAccent.withValues(alpha: 0.6)
                                : AppTheme.emeraldGreen.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            ReorderableDragStartListener(
                              index: index,
                              child: const MouseRegion(
                                cursor: SystemMouseCursors.grab,
                                child: Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(Icons.drag_indicator,
                                      color: Colors.white54, size: 20),
                                ),
                              ),
                            ),
                            Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: AppTheme.emeraldGreen
                                    .withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppTheme.emeraldGreen
                                      .withValues(alpha: 0.6),
                                ),
                              ),
                              child: Text(
                                '#${index + 1}',
                                style: const TextStyle(
                                  color: AppTheme.emeraldGreen,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildProductThumbnail(product, size: 46),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$restoName • ${product.category} • ${displayPriceTTC.toStringAsFixed(2)} € TTC',
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 4,
                                    children: [
                                      if (product.hasManualBadge)
                                        _buildManualBadgePill(product),
                                      if (product.isFeatured)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.amberAccent
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.amberAccent
                                                  .withValues(alpha: 0.6),
                                            ),
                                          ),
                                          child: const Text(
                                            '★ Resto',
                                            style: TextStyle(
                                              color: Colors.amberAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      if (isOutOfStock)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.orangeAccent
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.orangeAccent
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                          child: const Text(
                                            'Masqué : rupture',
                                            style: TextStyle(
                                              color: Colors.orangeAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      if (isHiddenResto)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.orangeAccent
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.orangeAccent
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                          child: const Text(
                                            'Masqué : resto caché',
                                            style: TextStyle(
                                              color: Colors.orangeAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (homeFeatured.length > 1)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        iconSize: 18,
                                        tooltip: 'Monter',
                                        onPressed: index > 0 && !_isBusy
                                            ? () => _moveHomeItem(
                                                homeFeatured, index, index - 1)
                                            : null,
                                        icon: Icon(
                                          Icons.arrow_upward,
                                          color: index > 0
                                              ? Colors.white70
                                              : Colors.white24,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        iconSize: 18,
                                        tooltip: 'Descendre',
                                        onPressed:
                                            index < homeFeatured.length - 1 &&
                                                    !_isBusy
                                                ? () => _moveHomeItem(
                                                    homeFeatured,
                                                    index,
                                                    index + 1)
                                                : null,
                                        icon: Icon(
                                          Icons.arrow_downward,
                                          color:
                                              index < homeFeatured.length - 1
                                                  ? Colors.white70
                                                  : Colors.white24,
                                        ),
                                      ),
                                    ],
                                  ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.redAccent,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: _isBusy
                                      ? null
                                      : () => _removeFromHome(product),
                                  icon: const Icon(Icons.close, size: 15),
                                  label: const Text(
                                    'Retirer',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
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
    );
  }

  Widget _buildCatalogFilterChip(
    HomeFeaturedCatalogFilter value,
    String label, {
    Color activeColor = AppTheme.emeraldGreen,
  }) {
    final selected = _catalogFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: activeColor.withValues(alpha: 0.2),
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(
        color: selected ? activeColor : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      side: BorderSide(color: selected ? activeColor : Colors.white24),
      onSelected: (_) => setState(() => _catalogFilter = value),
    );
  }

  Widget _buildCatalogPanel({
    required List<ProductModel> allProducts,
    required List<ProductModel> homeFeatured,
    required Map<String, String> restaurantNamesById,
    required Map<String, List<MenuTypeModel>> menuTypesByRestoId,
    required Set<String> hiddenRestaurantIds,
  }) {
    final positionMap = HomeFeaturedHelper.buildHomePositionMap(homeFeatured);
    final filteredCatalog = HomeFeaturedHelper.filterCatalog(
      products: allProducts,
      query: _searchQuery,
      restaurantId: _selectedRestaurantId,
      filter: _catalogFilter,
      restaurantNamesById: restaurantNamesById,
    );

    final sortedRestoEntries = restaurantNamesById.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    return GlassContainer(
      padding: const EdgeInsets.all(14),
      opacity: 0.08,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.restaurant_menu_rounded,
                  color: AppTheme.emeraldGreen, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Catalogue complet des plats (${filteredCatalog.length})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackFilters = constraints.maxWidth < 520;
              final searchField = TextField(
                controller: _searchCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search,
                      color: Colors.white54, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear,
                              color: Colors.white54, size: 16),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  hintText: 'Rechercher un plat, restaurant, catégorie...',
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white24),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white24),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: AppTheme.emeraldGreen),
                  ),
                ),
              );

              final restoDropdown = DropdownButtonFormField<String?>(
                initialValue: _selectedRestaurantId != null &&
                        restaurantNamesById.containsKey(_selectedRestaurantId)
                    ? _selectedRestaurantId
                    : null,
                isExpanded: true,
                dropdownColor: AppTheme.darkBackground,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white24),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white24),
                  ),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Tous les restaurants'),
                  ),
                  ...sortedRestoEntries.map(
                    (e) => DropdownMenuItem<String?>(
                      value: e.key,
                      child: Text(
                        hiddenRestaurantIds.contains(e.key)
                            ? '${e.value} (masqué)'
                            : e.value,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (val) => setState(() => _selectedRestaurantId = val),
              );

              if (stackFilters) {
                return Column(
                  children: [
                    searchField,
                    const SizedBox(height: 8),
                    restoDropdown,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 3, child: searchField),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: restoDropdown),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _buildCatalogFilterChip(
                HomeFeaturedCatalogFilter.all,
                'Tous (${allProducts.length})',
              ),
              _buildCatalogFilterChip(
                HomeFeaturedCatalogFilter.availableOnly,
                'Disponibles (${allProducts.where((p) => p.isAvailable).length})',
                activeColor: Colors.lightBlueAccent,
              ),
              _buildCatalogFilterChip(
                HomeFeaturedCatalogFilter.restaurantFeaturedOnly,
                'À la une (Resto) (${allProducts.where((p) => p.isFeatured).length})',
                activeColor: Colors.amberAccent,
              ),
              _buildCatalogFilterChip(
                HomeFeaturedCatalogFilter.homeFeaturedOnly,
                'En accueil (${homeFeatured.length})',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: filteredCatalog.isEmpty
                ? const Center(
                    child: Text(
                      'Aucun plat ne correspond à ces filtres.',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    itemCount: filteredCatalog.length,
                    itemBuilder: (context, index) {
                      final product = filteredCatalog[index];
                      final homePos = positionMap[product.id];
                      final isOnHome = homePos != null;
                      final restoName = restaurantNamesById[product.restaurantId] ??
                          (product.restaurantName?.trim().isNotEmpty == true
                              ? product.restaurantName!.trim()
                              : product.restaurantId);
                      final menuTypes =
                          menuTypesByRestoId[product.restaurantId] ?? const [];
                      final displayPriceTTC =
                          ProductMenuHelper.resolveDisplayPriceTTC(
                              product, menuTypes);
                      final isHiddenResto =
                          hiddenRestaurantIds.contains(product.restaurantId);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isOnHome
                              ? AppTheme.emeraldGreen.withValues(alpha: 0.08)
                              : Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isOnHome
                                ? AppTheme.emeraldGreen.withValues(alpha: 0.5)
                                : Colors.white12,
                          ),
                        ),
                        child: Row(
                          children: [
                            _buildProductThumbnail(product, size: 46),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$restoName • ${product.category} • ${displayPriceTTC.toStringAsFixed(2)} € TTC',
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 4,
                                    children: [
                                      if (product.hasManualBadge)
                                        _buildManualBadgePill(product),
                                      if (product.isFeatured)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.amberAccent
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.amberAccent
                                                  .withValues(alpha: 0.55),
                                            ),
                                          ),
                                          child: const Text(
                                            '★ Resto',
                                            style: TextStyle(
                                              color: Colors.amberAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      if (!product.isAvailable)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.redAccent
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.redAccent
                                                  .withValues(alpha: 0.6),
                                            ),
                                          ),
                                          child: const Text(
                                            'Rupture',
                                            style: TextStyle(
                                              color: Colors.redAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      if (isHiddenResto)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.orangeAccent
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: Colors.orangeAccent
                                                  .withValues(alpha: 0.6),
                                            ),
                                          ),
                                          child: const Text(
                                            'Resto masqué',
                                            style: TextStyle(
                                              color: Colors.orangeAccent,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            isOnHome
                                ? OutlinedButton.icon(
                                    onPressed: _isBusy
                                        ? null
                                        : () => _removeFromHome(product),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.emeraldGreen,
                                      side: const BorderSide(
                                          color: AppTheme.emeraldGreen),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                    ),
                                    icon: const Icon(Icons.check_circle,
                                        size: 16),
                                    label: Text(
                                      'Sur l’accueil (#$homePos)',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  )
                                : ElevatedButton.icon(
                                    onPressed: _isBusy
                                        ? null
                                        : () =>
                                            _addToHome(product, homeFeatured),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.emeraldGreen,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                    ),
                                    icon: const Icon(Icons.add_home_rounded,
                                        size: 16),
                                    label: const Text(
                                      'Ajouter à l’accueil',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 960;
        final isMobile = constraints.maxWidth < 700;

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _restaurantsStream,
          builder: (context, restoSnap) {
            if (restoSnap.hasError) {
              return Center(
                child: Text(
                  'Erreur restaurants : ${restoSnap.error}',
                  style: const TextStyle(color: Colors.redAccent),
                ),
              );
            }

            final Map<String, String> restaurantNamesById = {};
            final Map<String, List<MenuTypeModel>> menuTypesByRestoId = {};
            final Set<String> hiddenRestaurantIds = {};

            if (restoSnap.hasData) {
              for (final doc in restoSnap.data!.docs) {
                final data = doc.data();
                final name = (data['name'] ?? doc.id).toString().trim();
                restaurantNamesById[doc.id] = name.isNotEmpty ? name : doc.id;
                if (RestaurantModel.isHiddenMap(data)) {
                  hiddenRestaurantIds.add(doc.id);
                }
                if (data['menuTypes'] is List) {
                  menuTypesByRestoId[doc.id] = (data['menuTypes'] as List)
                      .whereType<Map>()
                      .map((e) => MenuTypeModel.fromJson(
                          Map<String, dynamic>.from(e)))
                      .toList();
                }
              }
            }

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _productsStream,
              builder: (context, prodSnap) {
                if (prodSnap.hasError) {
                  return Center(
                    child: Text(
                      'Erreur produits : ${prodSnap.error}',
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  );
                }
                if (!prodSnap.hasData || !restoSnap.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(
                        color: AppTheme.emeraldGreen),
                  );
                }

                final allProducts = prodSnap.data!.docs.map((doc) {
                  final data = Map<String, dynamic>.from(doc.data());
                  data['id'] = doc.id;
                  return ProductModel.fromJson(data);
                }).toList();

                final homeFeatured = ProductBadgeHelper.sortHomeFeaturedProducts(
                  allProducts.where((p) => p.isHomeFeatured),
                );
                final restaurantFeatured =
                    allProducts.where((p) => p.isFeatured).toList();

                final homePanel = _buildHomeSelectionPanel(
                  homeFeatured: homeFeatured,
                  restaurantNamesById: restaurantNamesById,
                  menuTypesByRestoId: menuTypesByRestoId,
                  hiddenRestaurantIds: hiddenRestaurantIds,
                );
                final catalogPanel = _buildCatalogPanel(
                  allProducts: allProducts,
                  homeFeatured: homeFeatured,
                  restaurantNamesById: restaurantNamesById,
                  menuTypesByRestoId: menuTypesByRestoId,
                  hiddenRestaurantIds: hiddenRestaurantIds,
                );

                return Padding(
                  padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(
                        isMobile: isMobile,
                        homeFeatured: homeFeatured,
                        restaurantFeatured: restaurantFeatured,
                        hiddenRestaurantIds: hiddenRestaurantIds,
                      ),
                      const SizedBox(height: 16),
                      if (isDesktop)
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 45, child: homePanel),
                              const SizedBox(width: 16),
                              Expanded(flex: 55, child: catalogPanel),
                            ],
                          ),
                        )
                      else ...[
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _mobileSectionIndex = 0),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _mobileSectionIndex == 0
                                          ? AppTheme.emeraldGreen
                                              .withValues(alpha: 0.25)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'Sélection Accueil (${homeFeatured.length})',
                                      style: TextStyle(
                                        color: _mobileSectionIndex == 0
                                            ? AppTheme.emeraldGreen
                                            : Colors.white70,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _mobileSectionIndex = 1),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _mobileSectionIndex == 1
                                          ? AppTheme.emeraldGreen
                                              .withValues(alpha: 0.25)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'Catalogue & Ajout',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: _mobileSectionIndex == 0
                              ? homePanel
                              : catalogPanel,
                        ),
                      ],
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
}
