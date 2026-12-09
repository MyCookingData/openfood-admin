import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/inventory_sync_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

enum _InventoryStockFilter { all, inStock, outOfStock }

class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> {
  String? _selectedRestaurantId;
  String _searchQuery = '';
  _InventoryStockFilter _filter = _InventoryStockFilter.all;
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
          ? ' • ${res.menuOptionsUpdated} option(s) menu, ${res.productOptionsUpdated} option(s) plat synchronisées'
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
    int totalMenuOpts = 0;
    int totalProductOpts = 0;

    try {
      final restaurants = await FirebaseFirestore.instance.collection('restaurants').get();
      for (final rDoc in restaurants.docs) {
        final rName = rDoc.data()['name']?.toString();
        final summary = await InventorySyncService.syncRestaurantOptionsToInventory(
          restaurantId: rDoc.id,
          restaurantName: rName,
        );
        totalCreated += summary.createdItems;
        totalMenuOpts += summary.linkedMenuOptions;
        totalProductOpts += summary.linkedProductOptions;
      }
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synchronisation terminée : $totalCreated article(s) créé(s), $totalMenuOpts option(s) menu et $totalProductOpts option(s) plat reliées.',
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
                          if (val != null) setState(() => _selectedRestaurantId = val);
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
                      SizedBox(
                        width: isMobile ? double.infinity : 300,
                        child: TextField(
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          decoration: const InputDecoration(
                            isDense: true,
                            prefixIcon: Icon(Icons.search, color: Colors.white54, size: 18),
                            hintText: 'Rechercher un article (ex: Coca, Frites...)',
                            hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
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
                              !item.name.toLowerCase().contains(_searchQuery)) {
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
                            maxCrossAxisExtent: 270,
                            mainAxisExtent: 165,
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
                                  if (menuCount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.amberAccent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Utilisé dans $menuCount menu(s)',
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
