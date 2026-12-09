import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

const Map<String, ({String label, IconData icon})> kAppParentCategoryIcons = {
  'outdoor_grill': (label: 'Grillades', icon: Icons.outdoor_grill),
  'set_meal': (label: 'Poisson / Plat', icon: Icons.set_meal),
  'dinner_dining': (label: 'Pasta / Assiette', icon: Icons.dinner_dining),
  'local_pizza': (label: 'Pizza', icon: Icons.local_pizza),
  'lunch_dining': (label: 'Burger / Sandwich', icon: Icons.lunch_dining),
  'local_drink': (label: 'Boissons', icon: Icons.local_drink),
  'kebab_dining': (label: 'Brochettes / Wrap', icon: Icons.kebab_dining),
  'bakery_dining': (label: 'Boulangerie / Viennoiserie', icon: Icons.bakery_dining),
  'icecream': (label: 'Glaces / Sucré', icon: Icons.icecream),
  'eco': (label: 'Salades / Vegan', icon: Icons.eco),
  'fastfood': (label: 'Street Food', icon: Icons.fastfood),
  'restaurant': (label: 'Gastronomie', icon: Icons.restaurant),
  'ramen_dining': (label: 'Asiatique / Bols', icon: Icons.ramen_dining),
  'tapas': (label: 'Tapas / À partager', icon: Icons.tapas),
  'local_bar': (label: 'Cocktails / Bar', icon: Icons.local_bar),
  'soup_kitchen': (label: 'Créole / Mijotés', icon: Icons.soup_kitchen),
  'cake': (label: 'Desserts / Pâtisserie', icon: Icons.cake),
  'local_cafe': (label: 'Café / Brunch', icon: Icons.local_cafe),
};

IconData resolveAppParentIcon(String iconKey) {
  return kAppParentCategoryIcons[iconKey]?.icon ?? Icons.restaurant_menu;
}

enum _DishCategoryAssignFilter { all, assigned, unassigned }

class CategoriesTab extends StatefulWidget {
  const CategoriesTab({super.key});

  @override
  State<CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends State<CategoriesTab> {
  _DishCategoryAssignFilter _assignFilter = _DishCategoryAssignFilter.all;
  String? _parentFilterId;

  DocumentReference<Map<String, dynamic>> get _parentConfigRef =>
      FirebaseFirestore.instance
          .collection('settings')
          .doc(AppParentCategoriesConfig.firestoreDocId);

  Future<void> _saveParentConfig(List<AppParentCategory> items) async {
    final normalized = <AppParentCategory>[];
    for (int i = 0; i < items.length; i++) {
      normalized.add(items[i].copyWith(order: i));
    }
    await _parentConfigRef.set(
      AppParentCategoriesConfig(items: normalized).toJson(),
      SetOptions(merge: true),
    );
  }

  void _showAddCategoryDialog(
    BuildContext context,
    List<AppParentCategory> parentCategories,
  ) {
    showDialog(
      context: context,
      builder: (_) => _CategoryDialog(parentCategories: parentCategories),
    );
  }

  void _showEditCategoryDialog(
    BuildContext context,
    CategoryModel category,
    List<AppParentCategory> parentCategories,
  ) {
    showDialog(
      context: context,
      builder: (_) => _CategoryDialog(
        category: category,
        parentCategories: parentCategories,
      ),
    );
  }

  void _showQuickAssignParentsDialog(
    BuildContext context,
    CategoryModel category,
    List<AppParentCategory> parentCategories,
  ) {
    showDialog(
      context: context,
      builder: (_) => _AssignParentsForCategoryDialog(
        category: category,
        parentCategories: parentCategories,
      ),
    );
  }

  void _showParentCategoryDialog(
    BuildContext context, {
    AppParentCategory? existing,
    required List<AppParentCategory> allParents,
  }) {
    showDialog(
      context: context,
      builder: (_) => _ParentCategoryDialog(
        existing: existing,
        onSave: (saved) async {
          final next = List<AppParentCategory>.from(allParents);
          final idx = next.indexWhere((p) => p.id == saved.id);
          if (idx != -1) {
            next[idx] = saved;
          } else {
            next.add(saved.copyWith(order: next.length));
          }
          await _saveParentConfig(next);
        },
      ),
    );
  }

  void _showBulkAssignDishCategoriesDialog(
    BuildContext context, {
    required AppParentCategory parent,
    required List<CategoryModel> dishCategories,
  }) {
    showDialog(
      context: context,
      builder: (_) => _BulkAssignDishCategoriesDialog(
        parent: parent,
        dishCategories: dishCategories,
      ),
    );
  }

  Future<void> _deleteParentCategory(
    BuildContext context, {
    required AppParentCategory target,
    required List<AppParentCategory> allParents,
    required List<CategoryModel> dishCategories,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Supprimer cette catégorie mère ?', style: TextStyle(color: Colors.white)),
        content: Text(
          '« ${target.name} » sera retirée du sélecteur mobile et détachée des catégories de plats associées.',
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
    if (confirm != true) return;

    final nextParents = allParents.where((p) => p.id != target.id).toList();
    await _saveParentConfig(nextParents);

    final batch = FirebaseFirestore.instance.batch();
    int batchCount = 0;
    for (final cat in dishCategories) {
      if (cat.parentCategoryIds.contains(target.id)) {
        final nextIds = cat.parentCategoryIds.where((id) => id != target.id).toList();
        batch.update(
          FirebaseFirestore.instance.collection('categories').doc(cat.id),
          {'parentCategoryIds': nextIds},
        );
        batchCount++;
      }
    }
    if (batchCount > 0) {
      await batch.commit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _parentConfigRef.snapshots(),
      builder: (context, parentSnap) {
        final parentConfig = (parentSnap.hasData && parentSnap.data!.exists)
            ? AppParentCategoriesConfig.fromJson(parentSnap.data!.data())
            : AppParentCategoriesConfig.defaults;
        final List<AppParentCategory> parentCategories = parentConfig.orderedItems;
        final Map<String, AppParentCategory> parentById = {
          for (final p in parentCategories) p.id: p,
        };

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('categories')
              .orderBy('order')
              .snapshots(),
          builder: (context, catSnap) {
            final List<CategoryModel> dishCategories = (catSnap.data?.docs ?? const [])
                .map((doc) {
                  final data = Map<String, dynamic>.from(doc.data() as Map);
                  data['id'] = doc.id;
                  return CategoryModel.fromJson(data);
                })
                .toList();

            return DefaultTabController(
              length: 2,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isMobile = constraints.maxWidth < 700;
                  return Padding(
                    padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Catégories & Sélecteur App',
                                    style: TextStyle(
                                      fontSize: isMobile ? 22 : 30,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  const Text(
                                    'Associez les catégories de plats des restaurants aux catégories mères visibles dans le sélecteur mobile.',
                                    style: TextStyle(color: Colors.white60, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: const TabBar(
                            indicatorColor: AppTheme.emeraldGreen,
                            labelColor: AppTheme.emeraldGreen,
                            unselectedLabelColor: Colors.white60,
                            dividerColor: Colors.transparent,
                            tabs: [
                              Tab(
                                icon: Icon(Icons.category_outlined, size: 18),
                                text: 'Catégories de Plats',
                              ),
                              Tab(
                                icon: Icon(Icons.account_tree_outlined, size: 18),
                                text: 'Catégories Mères (App)',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: TabBarView(
                            children: [
                              _buildDishCategoriesTab(
                                context,
                                isMobile: isMobile,
                                snapshot: catSnap,
                                dishCategories: dishCategories,
                                parentCategories: parentCategories,
                                parentById: parentById,
                              ),
                              _buildParentCategoriesTab(
                                context,
                                isMobile: isMobile,
                                parentCategories: parentCategories,
                                dishCategories: dishCategories,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDishCategoriesTab(
    BuildContext context, {
    required bool isMobile,
    required AsyncSnapshot<QuerySnapshot> snapshot,
    required List<CategoryModel> dishCategories,
    required List<AppParentCategory> parentCategories,
    required Map<String, AppParentCategory> parentById,
  }) {
    if (snapshot.hasError) {
      return Center(
        child: Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent)),
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
    }

    final bool isFiltered =
        _assignFilter != _DishCategoryAssignFilter.all || _parentFilterId != null;

    final filteredCategories = dishCategories.where((cat) {
      final validParents =
          cat.parentCategoryIds.where((id) => parentById.containsKey(id)).toList();
      if (_assignFilter == _DishCategoryAssignFilter.assigned && validParents.isEmpty) {
        return false;
      }
      if (_assignFilter == _DishCategoryAssignFilter.unassigned && validParents.isNotEmpty) {
        return false;
      }
      if (_parentFilterId != null && !validParents.contains(_parentFilterId)) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildAssignFilterChip(_DishCategoryAssignFilter.all, 'Toutes (${dishCategories.length})'),
                _buildAssignFilterChip(
                  _DishCategoryAssignFilter.assigned,
                  'Affectées (${dishCategories.where((c) => c.parentCategoryIds.any(parentById.containsKey)).length})',
                ),
                _buildAssignFilterChip(
                  _DishCategoryAssignFilter.unassigned,
                  'Non affectées (${dishCategories.where((c) => !c.parentCategoryIds.any(parentById.containsKey)).length})',
                ),
                if (parentCategories.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _parentFilterId != null ? AppTheme.emeraldGreen : Colors.white24,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: parentById.containsKey(_parentFilterId) ? _parentFilterId : null,
                        hint: const Text('Mère : Toutes', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        dropdownColor: AppTheme.darkBackground,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        isDense: true,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Mère : Toutes'),
                          ),
                          ...parentCategories.map(
                            (p) => DropdownMenuItem<String?>(
                              value: p.id,
                              child: Text('Mère : ${p.name}'),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _parentFilterId = v),
                      ),
                    ),
                  ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: () => _showAddCategoryDialog(context, parentCategories),
              icon: const Icon(Icons.add, size: 18),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emeraldGreen,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
              ),
              label: Text(isMobile ? 'Nouvelle' : 'Nouvelle Catégorie'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (dishCategories.isEmpty)
          const Expanded(
            child: GlassContainer(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Aucune catégorie trouvée. Créez-en une pour commencer.',
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ),
            ),
          )
        else if (filteredCategories.isEmpty)
          const Expanded(
            child: GlassContainer(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Aucune catégorie de plat ne correspond aux filtres.',
                  style: TextStyle(color: Colors.white60, fontSize: 15),
                ),
              ),
            ),
          )
        else
          Expanded(
            child: isFiltered
                ? ListView.builder(
                    itemCount: filteredCategories.length,
                    itemBuilder: (context, index) => _buildDishCategoryCard(
                      context,
                      cat: filteredCategories[index],
                      index: index,
                      allowReorder: false,
                      parentById: parentById,
                      parentCategories: parentCategories,
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    onReorder: (oldIndex, newIndex) {
                      if (newIndex > oldIndex) newIndex -= 1;
                      final reordered = List<CategoryModel>.from(dishCategories);
                      final item = reordered.removeAt(oldIndex);
                      reordered.insert(newIndex, item);

                      final batch = FirebaseFirestore.instance.batch();
                      for (int i = 0; i < reordered.length; i++) {
                        final docRef = FirebaseFirestore.instance
                            .collection('categories')
                            .doc(reordered[i].id);
                        batch.update(docRef, {'order': i});
                      }
                      batch.commit();
                    },
                    itemCount: dishCategories.length,
                    itemBuilder: (context, index) => _buildDishCategoryCard(
                      context,
                      cat: dishCategories[index],
                      index: index,
                      allowReorder: true,
                      parentById: parentById,
                      parentCategories: parentCategories,
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _buildDishCategoryCard(
    BuildContext context, {
    required CategoryModel cat,
    required int index,
    required bool allowReorder,
    required Map<String, AppParentCategory> parentById,
    required List<AppParentCategory> parentCategories,
  }) {
    final assignedParents = cat.parentCategoryIds
        .map((id) => parentById[id])
        .whereType<AppParentCategory>()
        .toList();

    return Card(
      key: ValueKey(cat.id),
      color: AppTheme.darkBackground,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: assignedParents.isNotEmpty
              ? AppTheme.emeraldGreen.withValues(alpha: 0.3)
              : Colors.white12,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: allowReorder
            ? ReorderableDragStartListener(
                index: index,
                child: const Icon(Icons.drag_handle, color: Colors.white54),
              )
            : const Icon(Icons.category_outlined, color: Colors.white38),
        title: Text(
          cat.name,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              'TVA par défaut : ${cat.defaultVatRate} %',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: assignedParents.isEmpty
                  ? [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amberAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.35)),
                        ),
                        child: const Text(
                          'Non affectée au sélecteur app',
                          style: TextStyle(color: Colors.amberAccent, fontSize: 11),
                        ),
                      ),
                    ]
                  : assignedParents
                      .map(
                        (p) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(resolveAppParentIcon(p.iconKey), size: 12, color: AppTheme.emeraldGreen),
                              const SizedBox(width: 4),
                              Text(
                                p.name,
                                style: const TextStyle(
                                  color: AppTheme.emeraldGreen,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Affecter aux catégories mères',
              icon: const Icon(Icons.account_tree_outlined, color: Colors.amberAccent),
              onPressed: () => _showQuickAssignParentsDialog(context, cat, parentCategories),
            ),
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit, color: Colors.blueAccent),
              onPressed: () => _showEditCategoryDialog(context, cat, parentCategories),
            ),
            IconButton(
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete, color: Colors.redAccent),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: AppTheme.darkBackground,
                    title: const Text('Supprimer ?', style: TextStyle(color: Colors.white)),
                    content: const Text('Cette action est irréversible.', style: TextStyle(color: Colors.white70)),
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
                  await FirebaseFirestore.instance.collection('categories').doc(cat.id).delete();
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildParentCategoriesTab(
    BuildContext context, {
    required bool isMobile,
    required List<AppParentCategory> parentCategories,
    required List<CategoryModel> dishCategories,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Ces catégories s’affichent dans le sélecteur horizontal Explorer de l’application mobile (après « Tout »).',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            ElevatedButton.icon(
              onPressed: () => _showParentCategoryDialog(context, allParents: parentCategories),
              icon: const Icon(Icons.add, size: 18),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.emeraldGreen,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
              ),
              label: Text(isMobile ? 'Nouvelle Mère' : 'Nouvelle Catégorie Mère'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            onReorder: (oldIndex, newIndex) async {
              if (newIndex > oldIndex) newIndex -= 1;
              final next = List<AppParentCategory>.from(parentCategories);
              final moved = next.removeAt(oldIndex);
              next.insert(newIndex, moved);
              await _saveParentConfig(next);
            },
            itemCount: parentCategories.length,
            itemBuilder: (context, index) {
              final parent = parentCategories[index];
              final linkedDishCats = dishCategories
                  .where((c) => c.parentCategoryIds.contains(parent.id))
                  .toList();

              return Card(
                key: ValueKey('parent_${parent.id}'),
                color: AppTheme.darkBackground,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: parent.isActive
                        ? AppTheme.emeraldGreen.withValues(alpha: 0.35)
                        : Colors.white12,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ReorderableDragStartListener(
                            index: index,
                            child: const Icon(Icons.drag_handle, color: Colors.white54),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                              border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.45)),
                            ),
                            child: Icon(
                              resolveAppParentIcon(parent.iconKey),
                              color: AppTheme.emeraldGreen,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      parent.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (!parent.isActive)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.redAccent.withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Masquée',
                                          style: TextStyle(color: Colors.redAccent, fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                                Text(
                                  'ID : ${parent.id} • ${linkedDishCats.length} catégorie(s) de plats affectée(s)',
                                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (!isMobile)
                            OutlinedButton.icon(
                              onPressed: () => _showBulkAssignDishCategoriesDialog(
                                context,
                                parent: parent,
                                dishCategories: dishCategories,
                              ),
                              icon: const Icon(Icons.checklist_rtl, size: 16),
                              label: const Text('Affecter des catégories de plats'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.amberAccent,
                                side: const BorderSide(color: Colors.amberAccent),
                              ),
                            ),
                          const SizedBox(width: 8),
                          Switch(
                            value: parent.isActive,
                            activeThumbColor: AppTheme.emeraldGreen,
                            onChanged: (val) async {
                              final next = List<AppParentCategory>.from(parentCategories);
                              next[index] = parent.copyWith(isActive: val);
                              await _saveParentConfig(next);
                            },
                          ),
                          IconButton(
                            tooltip: 'Modifier',
                            icon: const Icon(Icons.edit, color: Colors.blueAccent),
                            onPressed: () => _showParentCategoryDialog(
                              context,
                              existing: parent,
                              allParents: parentCategories,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Supprimer',
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                            onPressed: () => _deleteParentCategory(
                              context,
                              target: parent,
                              allParents: parentCategories,
                              dishCategories: dishCategories,
                            ),
                          ),
                        ],
                      ),
                      if (isMobile) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => _showBulkAssignDishCategoriesDialog(
                            context,
                            parent: parent,
                            dishCategories: dishCategories,
                          ),
                          icon: const Icon(Icons.checklist_rtl, size: 16),
                          label: const Text('Affecter des catégories de plats'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.amberAccent,
                            side: const BorderSide(color: Colors.amberAccent),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (linkedDishCats.isEmpty)
                        const Text(
                          'Aucune catégorie de plat affectée (affichera uniquement les plats portant le même nom).',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: linkedDishCats
                              .map(
                                (c) => Chip(
                                  backgroundColor: Colors.white.withValues(alpha: 0.07),
                                  side: const BorderSide(color: Colors.white24),
                                  label: Text(
                                    c.name,
                                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                              )
                              .toList(),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAssignFilterChip(_DishCategoryAssignFilter value, String label) {
    final selected = _assignFilter == value;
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
      onSelected: (_) => setState(() => _assignFilter = value),
    );
  }
}

class _CategoryDialog extends StatefulWidget {
  final CategoryModel? category;
  final List<AppParentCategory> parentCategories;

  const _CategoryDialog({
    this.category,
    required this.parentCategories,
  });

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _nameCtrl = TextEditingController();
  final _vatCtrl = TextEditingController(text: '2.1');
  final Set<String> _selectedParentIds = {};
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.category != null) {
      _nameCtrl.text = widget.category!.name;
      _vatCtrl.text = widget.category!.defaultVatRate.toString();
      _selectedParentIds.addAll(widget.category!.parentCategoryIds);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _vatCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) return;

    setState(() => _isLoading = true);
    try {
      final vat = double.tryParse(_vatCtrl.text.replaceAll(',', '.')) ?? 2.1;
      final collection = FirebaseFirestore.instance.collection('categories');
      final orderedParents = widget.parentCategories
          .where((p) => _selectedParentIds.contains(p.id))
          .map((p) => p.id)
          .toList();

      if (widget.category == null) {
        final snapshot = await collection.get();
        final order = snapshot.docs.length;
        final newDoc = collection.doc();
        await newDoc.set({
          'name': _nameCtrl.text.trim(),
          'defaultVatRate': vat,
          'order': order,
          'parentCategoryIds': orderedParents,
        });
      } else {
        await collection.doc(widget.category!.id).update({
          'name': _nameCtrl.text.trim(),
          'defaultVatRate': vat,
          'parentCategoryIds': orderedParents,
        });
      }

      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur : $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: Text(
        widget.category == null ? 'Nouvelle Catégorie' : 'Modifier Catégorie',
        style: const TextStyle(color: Colors.white),
      ),
      content: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Nom de la catégorie (ex: Burgers, Poulet...)',
                  labelStyle: TextStyle(color: Colors.white54),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _vatCtrl,
                style: const TextStyle(color: Colors.white),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'TVA par défaut (%)',
                  labelStyle: TextStyle(color: Colors.white54),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Catégorie(s) mère(s) dans le sélecteur de l’app',
                style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 6),
              if (widget.parentCategories.isEmpty)
                const Text(
                  'Aucune catégorie mère configurée.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.parentCategories.map((p) {
                    final selected = _selectedParentIds.contains(p.id);
                    return FilterChip(
                      selected: selected,
                      avatar: Icon(
                        resolveAppParentIcon(p.iconKey),
                        size: 15,
                        color: selected ? AppTheme.emeraldGreen : Colors.white60,
                      ),
                      label: Text(p.name),
                      selectedColor: AppTheme.emeraldGreen.withValues(alpha: 0.22),
                      backgroundColor: Colors.white10,
                      checkmarkColor: AppTheme.emeraldGreen,
                      labelStyle: TextStyle(
                        color: selected ? AppTheme.emeraldGreen : Colors.white70,
                        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      side: BorderSide(
                        color: selected ? AppTheme.emeraldGreen : Colors.white24,
                      ),
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _selectedParentIds.add(p.id);
                          } else {
                            _selectedParentIds.remove(p.id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler', style: TextStyle(color: Colors.white54)),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
          child: _isLoading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _AssignParentsForCategoryDialog extends StatefulWidget {
  final CategoryModel category;
  final List<AppParentCategory> parentCategories;

  const _AssignParentsForCategoryDialog({
    required this.category,
    required this.parentCategories,
  });

  @override
  State<_AssignParentsForCategoryDialog> createState() =>
      _AssignParentsForCategoryDialogState();
}

class _AssignParentsForCategoryDialogState
    extends State<_AssignParentsForCategoryDialog> {
  final Set<String> _selected = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected.addAll(widget.category.parentCategoryIds);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final orderedIds = widget.parentCategories
          .where((p) => _selected.contains(p.id))
          .map((p) => p.id)
          .toList();
      await FirebaseFirestore.instance
          .collection('categories')
          .doc(widget.category.id)
          .update({'parentCategoryIds': orderedIds});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: Text(
        'Affecter « ${widget.category.name} »',
        style: const TextStyle(color: Colors.white),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
        child: ListView(
          shrinkWrap: true,
          children: widget.parentCategories
              .map(
                (p) => CheckboxListTile(
                  value: _selected.contains(p.id),
                  activeColor: AppTheme.emeraldGreen,
                  secondary: Icon(resolveAppParentIcon(p.iconKey), color: AppTheme.emeraldGreen),
                  title: Text(p.name, style: const TextStyle(color: Colors.white)),
                  subtitle: p.isActive
                      ? null
                      : const Text('Masquée dans l’app', style: TextStyle(color: Colors.redAccent, fontSize: 11)),
                  onChanged: (val) {
                    setState(() {
                      if (val == true) {
                        _selected.add(p.id);
                      } else {
                        _selected.remove(p.id);
                      }
                    });
                  },
                ),
              )
              .toList(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _ParentCategoryDialog extends StatefulWidget {
  final AppParentCategory? existing;
  final Future<void> Function(AppParentCategory saved) onSave;

  const _ParentCategoryDialog({
    this.existing,
    required this.onSave,
  });

  @override
  State<_ParentCategoryDialog> createState() => _ParentCategoryDialogState();
}

class _ParentCategoryDialogState extends State<_ParentCategoryDialog> {
  final _nameCtrl = TextEditingController();
  late String _iconKey;
  late bool _isActive;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.existing?.name ?? '';
    _iconKey = widget.existing?.iconKey ?? 'restaurant';
    _isActive = widget.existing?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String _slugify(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[àáâãäå]'), 'a')
        .replaceAll(RegExp(r'[èéêë]'), 'e')
        .replaceAll(RegExp(r'[ìíîï]'), 'i')
        .replaceAll(RegExp(r'[òóôõö]'), 'o')
        .replaceAll(RegExp(r'[ùúûü]'), 'u')
        .replaceAll(RegExp(r'ç'), 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'cat_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned;
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    setState(() => _saving = true);
    try {
      final target = widget.existing != null
          ? widget.existing!.copyWith(
              name: name,
              iconKey: _iconKey,
              isActive: _isActive,
            )
          : AppParentCategory(
              id: _slugify(name),
              name: name,
              iconKey: _iconKey,
              isActive: _isActive,
            );
      await widget.onSave(target);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: Text(
        widget.existing == null ? 'Nouvelle Catégorie Mère' : 'Modifier « ${widget.existing!.name} »',
        style: const TextStyle(color: Colors.white),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Nom affiché dans l’app (ex: Grillades, Burgers, Créole)',
                  labelStyle: TextStyle(color: Colors.white54),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _isActive,
                activeThumbColor: AppTheme.emeraldGreen,
                title: const Text('Visible dans le sélecteur mobile', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                onChanged: (v) => setState(() => _isActive = v),
              ),
              const SizedBox(height: 10),
              const Text(
                'Icône du sélecteur',
                style: TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kAppParentCategoryIcons.entries.map((entry) {
                  final selected = _iconKey == entry.key;
                  return InkWell(
                    onTap: () => setState(() => _iconKey = entry.key),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppTheme.emeraldGreen.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? AppTheme.emeraldGreen : Colors.white12,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            entry.value.icon,
                            size: 16,
                            color: selected ? AppTheme.emeraldGreen : Colors.white70,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            entry.value.label,
                            style: TextStyle(
                              color: selected ? AppTheme.emeraldGreen : Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _BulkAssignDishCategoriesDialog extends StatefulWidget {
  final AppParentCategory parent;
  final List<CategoryModel> dishCategories;

  const _BulkAssignDishCategoriesDialog({
    required this.parent,
    required this.dishCategories,
  });

  @override
  State<_BulkAssignDishCategoriesDialog> createState() =>
      _BulkAssignDishCategoriesDialogState();
}

class _BulkAssignDishCategoriesDialogState
    extends State<_BulkAssignDishCategoriesDialog> {
  final Set<String> _checkedCategoryIds = {};
  String _search = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final cat in widget.dishCategories) {
      if (cat.parentCategoryIds.contains(widget.parent.id)) {
        _checkedCategoryIds.add(cat.id);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final batch = FirebaseFirestore.instance.batch();
      int updates = 0;

      for (final cat in widget.dishCategories) {
        final had = cat.parentCategoryIds.contains(widget.parent.id);
        final shouldHave = _checkedCategoryIds.contains(cat.id);
        if (had != shouldHave) {
          final nextIds = List<String>.from(cat.parentCategoryIds);
          if (shouldHave) {
            if (!nextIds.contains(widget.parent.id)) {
              nextIds.add(widget.parent.id);
            }
          } else {
            nextIds.removeWhere((id) => id == widget.parent.id);
          }
          batch.update(
            FirebaseFirestore.instance.collection('categories').doc(cat.id),
            {'parentCategoryIds': nextIds},
          );
          updates++;
        }
      }

      if (updates > 0) {
        await batch.commit();
      }
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '« ${widget.parent.name} » : ${_checkedCategoryIds.length} catégorie(s) de plats affectée(s).',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.dishCategories.where((c) {
      if (_search.isEmpty) return true;
      return c.name.toLowerCase().contains(_search);
    }).toList();

    return AlertDialog(
      backgroundColor: AppTheme.darkBackground,
      title: Row(
        children: [
          Icon(resolveAppParentIcon(widget.parent.iconKey), color: AppTheme.emeraldGreen),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Catégories de plats → ${widget.parent.name}',
              style: const TextStyle(color: Colors.white, fontSize: 17),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        height: 440,
        child: Column(
          children: [
            TextField(
              style: const TextStyle(color: Colors.white, fontSize: 13.5),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, color: Colors.white54, size: 18),
                hintText: 'Filtrer les catégories de plats...',
                hintStyle: TextStyle(color: Colors.white38),
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
              ),
              onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text('Aucune catégorie trouvée.', style: TextStyle(color: Colors.white54)),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final cat = filtered[index];
                        final checked = _checkedCategoryIds.contains(cat.id);
                        return CheckboxListTile(
                          value: checked,
                          activeColor: AppTheme.emeraldGreen,
                          title: Text(cat.name, style: const TextStyle(color: Colors.white)),
                          subtitle: Text(
                            'TVA ${cat.defaultVatRate} %',
                            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                          ),
                          onChanged: (val) {
                            setState(() {
                              if (val == true) {
                                _checkedCategoryIds.add(cat.id);
                              } else {
                                _checkedCategoryIds.remove(cat.id);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Enregistrer les affectations'),
        ),
      ],
    );
  }
}
