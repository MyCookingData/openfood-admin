import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';

class InventoryToggleResult {
  final int menuOptionsUpdated;
  final int productOptionsUpdated;
  final int productsUpdated;

  const InventoryToggleResult({
    this.menuOptionsUpdated = 0,
    this.productOptionsUpdated = 0,
    this.productsUpdated = 0,
  });

  int get totalUpdated =>
      menuOptionsUpdated + productOptionsUpdated + productsUpdated;
}

class InventorySyncSummary {
  final int createdItems;
  final int linkedMenuOptions;
  final int linkedProductOptions;
  final List<MenuTypeModel> updatedMenuTypes;

  const InventorySyncSummary({
    this.createdItems = 0,
    this.linkedMenuOptions = 0,
    this.linkedProductOptions = 0,
    this.updatedMenuTypes = const [],
  });
}

/// Service partagé de synchronisation bidirectionnelle entre l'inventaire (`inventory_items`),
/// les formules de menus (`restaurants/{id}.menuTypes`) et les produits (`products`).
class InventorySyncService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static List<String> restaurantKeys(
    String restaurantId, [
    String? restaurantName,
  ]) {
    final cleanId = restaurantId.trim();
    final cleanName = (restaurantName ?? '').trim();
    final keys = <String>[];
    if (cleanId.isNotEmpty) keys.add(cleanId);
    if (cleanName.isNotEmpty && cleanName != cleanId) keys.add(cleanName);
    return keys;
  }

  static Future<void> _commitChunkedUpdates(
    List<({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>
        writes, {
    bool isSet = false,
  }) async {
    const int chunkSize = 400;
    for (int i = 0; i < writes.length; i += chunkSize) {
      final batch = _db.batch();
      final end = (i + chunkSize < writes.length) ? i + chunkSize : writes.length;
      for (int j = i; j < end; j++) {
        final w = writes[j];
        if (isSet) {
          batch.set(w.ref, w.data);
        } else {
          batch.update(w.ref, w.data);
        }
      }
      await batch.commit();
    }
  }

  /// Met à jour un article d'inventaire et propage sa disponibilité à :
  /// 1) `restaurants/{restaurantId}.menuTypes[].contentGroups[].options`
  /// 2) `products[].modifierGroups[].options` et `products[].isAvailable` (si lié)
  static Future<InventoryToggleResult> setItemAvailability({
    required String restaurantId,
    String? restaurantName,
    required String itemId,
    required String itemName,
    required bool isAvailable,
  }) async {
    await _db.collection('inventory_items').doc(itemId).update({
      'isAvailable': isAvailable,
    });

    int menuOptionsUpdated = 0;
    int productOptionsUpdated = 0;
    int productsUpdated = 0;

    final restoRef = _db.collection('restaurants').doc(restaurantId);
    final restoSnap = await restoRef.get();
    String? resolvedRestoName = restaurantName;

    if (restoSnap.exists && restoSnap.data() != null) {
      final rData = Map<String, dynamic>.from(restoSnap.data()!);
      rData['id'] = restoSnap.id;
      final resto = RestaurantModel.fromJson(rData);
      if ((resolvedRestoName ?? '').trim().isEmpty && resto.name.trim().isNotEmpty) {
        resolvedRestoName = resto.name;
      }

      if (resto.menuTypes.isNotEmpty) {
        final menuRes = InventorySyncHelper.applyAvailabilityToMenuTypes(
          resto.menuTypes,
          inventoryItemId: itemId,
          inventoryItemName: itemName,
          isAvailable: isAvailable,
        );
        if (menuRes.changed) {
          menuOptionsUpdated = menuRes.updatedCount;
          await restoRef.set(
            {'menuTypes': menuRes.menuTypes.map((e) => e.toJson()).toList()},
            SetOptions(merge: true),
          );
        }
      }
    }

    final keys = restaurantKeys(restaurantId, resolvedRestoName);
    if (keys.isNotEmpty) {
      final prodSnap = await _db
          .collection('products')
          .where('restaurantId', whereIn: keys)
          .get();

      final pendingWrites = <({
        DocumentReference<Map<String, dynamic>> ref,
        Map<String, dynamic> data,
      })>[];

      for (final pDoc in prodSnap.docs) {
        final pData = Map<String, dynamic>.from(pDoc.data());
        pData['id'] = pDoc.id;
        final product = ProductModel.fromJson(pData);

        final groupRes = InventorySyncHelper.applyAvailabilityToGroups(
          product.modifierGroups,
          inventoryItemId: itemId,
          inventoryItemName: itemName,
          isAvailable: isAvailable,
        );

        final directProductMatch =
            product.linkedInventoryItemId == itemId &&
                product.isAvailable != isAvailable;

        if (groupRes.changed || directProductMatch) {
          final Map<String, dynamic> updateData = {};
          if (groupRes.changed) {
            updateData['modifierGroups'] =
                groupRes.groups.map((e) => e.toJson()).toList();
            productOptionsUpdated += groupRes.updatedCount;
          }
          if (directProductMatch) {
            updateData['isAvailable'] = isAvailable;
            productsUpdated++;
          }
          pendingWrites.add((ref: pDoc.reference, data: updateData));
        }
      }

      if (pendingWrites.isNotEmpty) {
        await _commitChunkedUpdates(pendingWrites);
      }
    }

    return InventoryToggleResult(
      menuOptionsUpdated: menuOptionsUpdated,
      productOptionsUpdated: productOptionsUpdated,
      productsUpdated: productsUpdated,
    );
  }

  /// Synchronise toutes les options (types de menus + options de plats) d'un restaurant
  /// avec `inventory_items` : crée les articles manquants, lie les options orphelines,
  /// et applique l'état réel de stock de `inventory_items` sans jamais écraser une rupture.
  static Future<InventorySyncSummary> syncRestaurantOptionsToInventory({
    required String restaurantId,
    String? restaurantName,
  }) async {
    final restoRef = _db.collection('restaurants').doc(restaurantId);
    final restoSnap = await restoRef.get();
    RestaurantModel? resto;
    String? resolvedName = restaurantName;

    if (restoSnap.exists && restoSnap.data() != null) {
      final rData = Map<String, dynamic>.from(restoSnap.data()!);
      rData['id'] = restoSnap.id;
      resto = RestaurantModel.fromJson(rData);
      if ((resolvedName ?? '').trim().isEmpty && resto.name.trim().isNotEmpty) {
        resolvedName = resto.name;
      }
    }

    final keys = restaurantKeys(restaurantId, resolvedName);
    if (keys.isEmpty) {
      return const InventorySyncSummary();
    }

    final invSnap = await _db
        .collection('inventory_items')
        .where('restaurantId', whereIn: keys)
        .get();

    final Map<String, InventoryItemModel> byId = {};
    final Map<String, InventoryItemModel> byNormName = {};

    for (final doc in invSnap.docs) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      final item = InventoryItemModel.fromJson(data);
      byId[doc.id] = item;
      final norm = InventorySyncHelper.normalizeName(item.name);
      if (norm.isNotEmpty && !byNormName.containsKey(norm)) {
        byNormName[norm] = item;
      }
    }

    int createdItems = 0;
    int linkedMenuOptions = 0;
    int linkedProductOptions = 0;

    final pendingNewItems = <({
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> data,
    })>[];

    ProductModifierOption resolveOption(
      ProductModifierOption opt, {
      required void Function() onLinked,
    }) {
      final cleanName = opt.name.trim();
      if (cleanName.isEmpty) return opt;
      final normName = InventorySyncHelper.normalizeName(cleanName);
      final currentLinked = opt.linkedInventoryItemId?.trim() ?? '';

      if (currentLinked.isNotEmpty && byId.containsKey(currentLinked)) {
        final existing = byId[currentLinked]!;
        if (InventorySyncHelper.normalizeName(existing.name) == normName) {
          if (opt.isAvailable != existing.isAvailable) {
            onLinked();
            return ProductModifierOption(
              id: opt.id,
              name: opt.name,
              extraPrice: opt.extraPrice,
              isAvailable: existing.isAvailable,
              linkedInventoryItemId: existing.id,
            );
          }
          return opt;
        }
      }

      if (byNormName.containsKey(normName)) {
        final matched = byNormName[normName]!;
        if (opt.linkedInventoryItemId != matched.id ||
            opt.isAvailable != matched.isAvailable) {
          onLinked();
        }
        return ProductModifierOption(
          id: opt.id,
          name: opt.name,
          extraPrice: opt.extraPrice,
          isAvailable: matched.isAvailable,
          linkedInventoryItemId: matched.id,
        );
      }

      final newRef = _db.collection('inventory_items').doc();
      final created = InventoryItemModel(
        id: newRef.id,
        restaurantId: restaurantId,
        name: cleanName,
        isAvailable: opt.isAvailable,
      );
      byId[created.id] = created;
      byNormName[normName] = created;
      pendingNewItems.add((ref: newRef, data: created.toJson()));
      createdItems++;
      onLinked();

      return ProductModifierOption(
        id: opt.id,
        name: opt.name,
        extraPrice: opt.extraPrice,
        isAvailable: created.isAvailable,
        linkedInventoryItemId: created.id,
      );
    }

    // 1. Synchroniser les options des types de menus
    List<MenuTypeModel> finalMenuTypes = resto?.menuTypes ?? const [];
    bool menuChanged = false;

    if (resto != null && resto.menuTypes.isNotEmpty) {
      final List<MenuTypeModel> nextMenus = [];
      for (final mt in resto.menuTypes) {
        final List<ProductModifierGroup> nextGroups = [];
        for (final group in mt.contentGroups) {
          final List<ProductModifierOption> nextOpts = [];
          for (final opt in group.options) {
            nextOpts.add(
              resolveOption(
                opt,
                onLinked: () {
                  menuChanged = true;
                  linkedMenuOptions++;
                },
              ),
            );
          }
          nextGroups.add(
            ProductModifierGroup(
              id: group.id,
              name: group.name,
              minSelections: group.minSelections,
              maxSelections: group.maxSelections,
              options: nextOpts,
            ),
          );
        }
        nextMenus.add(mt.copyWith(contentGroups: nextGroups));
      }
      finalMenuTypes = nextMenus;
    }

    // 2. Synchroniser les options de tous les produits
    final prodSnap = await _db
        .collection('products')
        .where('restaurantId', whereIn: keys)
        .get();

    final pendingProductUpdates = <({
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> data,
    })>[];

    for (final pDoc in prodSnap.docs) {
      final pData = Map<String, dynamic>.from(pDoc.data());
      pData['id'] = pDoc.id;
      final product = ProductModel.fromJson(pData);

      bool prodChanged = false;
      final List<ProductModifierGroup> nextGroups = [];
      for (final group in product.modifierGroups) {
        final List<ProductModifierOption> nextOpts = [];
        for (final opt in group.options) {
          nextOpts.add(
            resolveOption(
              opt,
              onLinked: () {
                prodChanged = true;
                linkedProductOptions++;
              },
            ),
          );
        }
        nextGroups.add(
          ProductModifierGroup(
            id: group.id,
            name: group.name,
            minSelections: group.minSelections,
            maxSelections: group.maxSelections,
            options: nextOpts,
          ),
        );
      }

      bool directAvailChanged = false;
      bool nextDirectAvail = product.isAvailable;
      if (product.linkedInventoryItemId != null &&
          byId.containsKey(product.linkedInventoryItemId)) {
        final invAvail = byId[product.linkedInventoryItemId!]!.isAvailable;
        if (product.isAvailable != invAvail) {
          nextDirectAvail = invAvail;
          directAvailChanged = true;
        }
      }

      if (prodChanged || directAvailChanged) {
        pendingProductUpdates.add((
          ref: pDoc.reference,
          data: {
            if (prodChanged)
              'modifierGroups': nextGroups.map((e) => e.toJson()).toList(),
            if (directAvailChanged) 'isAvailable': nextDirectAvail,
          },
        ));
      }
    }

    if (pendingNewItems.isNotEmpty) {
      await _commitChunkedUpdates(pendingNewItems, isSet: true);
    }

    if (menuChanged && resto != null) {
      await restoRef.set(
        {'menuTypes': finalMenuTypes.map((e) => e.toJson()).toList()},
        SetOptions(merge: true),
      );
    }

    if (pendingProductUpdates.isNotEmpty) {
      await _commitChunkedUpdates(pendingProductUpdates);
    }

    return InventorySyncSummary(
      createdItems: createdItems,
      linkedMenuOptions: linkedMenuOptions,
      linkedProductOptions: linkedProductOptions,
      updatedMenuTypes: finalMenuTypes,
    );
  }

  /// Supprime un article d'inventaire et nettoie les liens orphelins sur les menus et plats.
  static Future<void> deleteInventoryItem({
    required String restaurantId,
    String? restaurantName,
    required String itemId,
  }) async {
    await _db.collection('inventory_items').doc(itemId).delete();

    final restoRef = _db.collection('restaurants').doc(restaurantId);
    final restoSnap = await restoRef.get();
    String? resolvedRestoName = restaurantName;

    if (restoSnap.exists && restoSnap.data() != null) {
      final rData = Map<String, dynamic>.from(restoSnap.data()!);
      rData['id'] = restoSnap.id;
      final resto = RestaurantModel.fromJson(rData);
      if ((resolvedRestoName ?? '').trim().isEmpty && resto.name.trim().isNotEmpty) {
        resolvedRestoName = resto.name;
      }

      if (resto.menuTypes.isNotEmpty) {
        final res = InventorySyncHelper.unlinkInventoryItemFromMenuTypes(
          resto.menuTypes,
          itemId,
        );
        if (res.changed) {
          await restoRef.set(
            {'menuTypes': res.menuTypes.map((e) => e.toJson()).toList()},
            SetOptions(merge: true),
          );
        }
      }
    }

    final keys = restaurantKeys(restaurantId, resolvedRestoName);
    if (keys.isEmpty) return;

    final prodSnap = await _db
        .collection('products')
        .where('restaurantId', whereIn: keys)
        .get();

    final pendingUpdates = <({
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> data,
    })>[];

    for (final pDoc in prodSnap.docs) {
      final pData = Map<String, dynamic>.from(pDoc.data());
      pData['id'] = pDoc.id;
      final product = ProductModel.fromJson(pData);

      final res = InventorySyncHelper.unlinkInventoryItemFromGroups(
        product.modifierGroups,
        itemId,
      );
      final unlinkDirect = product.linkedInventoryItemId == itemId;

      if (res.changed || unlinkDirect) {
        pendingUpdates.add((
          ref: pDoc.reference,
          data: {
            if (res.changed)
              'modifierGroups': res.groups.map((e) => e.toJson()).toList(),
            if (unlinkDirect) 'linkedInventoryItemId': null,
          },
        ));
      }
    }

    if (pendingUpdates.isNotEmpty) {
      await _commitChunkedUpdates(pendingUpdates);
    }
  }
}
