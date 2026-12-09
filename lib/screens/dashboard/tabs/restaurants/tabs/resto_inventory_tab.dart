import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../../../services/inventory_sync_service.dart';
import '../../../../../theme/app_theme.dart';
import '../../../../../widgets/glass_container.dart';

enum _RestoStockFilter { all, inStock, outOfStock }

class RestoInventoryTab extends StatefulWidget {
  final RestaurantModel restaurant;
  const RestoInventoryTab({super.key, required this.restaurant});

  @override
  State<RestoInventoryTab> createState() => _RestoInventoryTabState();
}

class _RestoInventoryTabState extends State<RestoInventoryTab> {
  String _searchQuery = '';
  _RestoStockFilter _filter = _RestoStockFilter.all;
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synchronisé : ${summary.createdItems} article(s) créé(s), ${summary.linkedMenuOptions} option(s) menu et ${summary.linkedProductOptions} option(s) plat reliées.',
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
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat mises à jour'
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
                  SizedBox(
                    width: isMobile ? double.infinity : 280,
                    child: TextField(
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, color: Colors.white54, size: 18),
                        hintText: 'Rechercher un article...',
                        hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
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

                    final items = snapshot.data!.docs.map((doc) {
                      final data = Map<String, dynamic>.from(doc.data() as Map);
                      data['id'] = doc.id;
                      return InventoryItemModel.fromJson(data);
                    }).where((item) {
                      if (_searchQuery.isNotEmpty &&
                          !item.name.toLowerCase().contains(_searchQuery)) {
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
                        final subtitleParts = <String>[
                          item.isAvailable ? 'En stock' : 'Rupture de stock',
                          if (menuCount > 0) 'Utilisé dans $menuCount menu(s)',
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
                ),
              ),
            ],
          ),
        );
      },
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
