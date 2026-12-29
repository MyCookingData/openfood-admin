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
  final int mergedDuplicates;
  final int linkedMenuOptions;
  final int linkedProductOptions;
  final int linkedDirectProducts;
  final List<MenuTypeModel> updatedMenuTypes;

  const InventorySyncSummary({
    this.createdItems = 0,
    this.mergedDuplicates = 0,
    this.linkedMenuOptions = 0,
    this.linkedProductOptions = 0,
    this.linkedDirectProducts = 0,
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

  static Future<void> _commitChunkedDeletes(
    List<DocumentReference<Map<String, dynamic>>> refs,
  ) async {
    const int chunkSize = 400;
    for (int i = 0; i < refs.length; i += chunkSize) {
      final batch = _db.batch();
      final end = (i + chunkSize < refs.length) ? i + chunkSize : refs.length;
      for (int j = i; j < end; j++) {
        batch.delete(refs[j]);
      }
      await batch.commit();
    }
  }

  /// Met à jour un article d'inventaire et propage sa disponibilité à :
  /// 1) `restaurants/{restaurantId}.menuTypes[].contentGroups[].options`
  /// 2) `products[].modifierGroups[].options`
  /// 3) `products[].isAvailable` (lien direct par ID ou nom normalisé)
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
      final normTarget = InventorySyncHelper.normalizeName(itemName);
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

        final directProductMatch = InventorySyncHelper.matchesProduct(
          product,
          inventoryItemId: itemId,
          normalizedItemName: normTarget,
        );
        final needsDirectUpdate = directProductMatch &&
            (product.isAvailable != isAvailable ||
                product.linkedInventoryItemId != itemId);

        if (groupRes.changed || needsDirectUpdate) {
          final Map<String, dynamic> updateData = {};
          if (groupRes.changed) {
            updateData['modifierGroups'] =
                groupRes.groups.map((e) => e.toJson()).toList();
            productOptionsUpdated += groupRes.updatedCount;
          }
          if (needsDirectUpdate) {
            if (product.isAvailable != isAvailable) {
              updateData['isAvailable'] = isAvailable;
              productsUpdated++;
            }
            if (product.linkedInventoryItemId != itemId) {
              updateData['linkedInventoryItemId'] = itemId;
            }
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

  /// Met à jour la disponibilité d'un plat de la carte et propage automatiquement
  /// la rupture / remise en stock aux articles d'inventaire et options de menus associés.
  static Future<InventoryToggleResult> setProductAvailability({
    required String restaurantId,
    String? restaurantName,
    required ProductModel product,
    required bool isAvailable,
  }) async {
    await _db.collection('products').doc(product.id).update({
      'isAvailable': isAvailable,
    });

    final keys = restaurantKeys(restaurantId, restaurantName);
    if (keys.isEmpty) {
      return const InventoryToggleResult(productsUpdated: 1);
    }

    final invSnap = await _db
        .collection('inventory_items')
        .where('restaurantId', whereIn: keys)
        .get();

    final normProd = InventorySyncHelper.normalizeName(product.name);
    QueryDocumentSnapshot<Map<String, dynamic>>? matched;

    for (final doc in invSnap.docs) {
      if (product.linkedInventoryItemId != null &&
          product.linkedInventoryItemId!.isNotEmpty &&
          doc.id == product.linkedInventoryItemId) {
        matched = doc;
        break;
      }
      final invName = (doc.data()['name'] ?? '').toString();
      if (normProd.isNotEmpty &&
          InventorySyncHelper.normalizeName(invName) == normProd) {
        matched = doc;
        break;
      }
    }

    if (matched == null) {
      return const InventoryToggleResult(productsUpdated: 1);
    }

    final itemName = (matched.data()['name'] ?? product.name).toString();
    final res = await setItemAvailability(
      restaurantId: restaurantId,
      restaurantName: restaurantName,
      itemId: matched.id,
      itemName: itemName,
      isAvailable: isAvailable,
    );
    return InventoryToggleResult(
      menuOptionsUpdated: res.menuOptionsUpdated,
      productOptionsUpdated: res.productOptionsUpdated,
      productsUpdated: res.productsUpdated + 1,
    );
  }

  /// Met à jour la disponibilité de plusieurs plats d'un même restaurant en masse
  /// en réutilisant [setProductAvailability] afin de préserver la synchronisation
  /// complète avec `inventory_items`, les formules menus et les options de plats.
  static Future<InventoryToggleResult> setProductsAvailabilityBulk({
    required String restaurantId,
    String? restaurantName,
    required List<ProductModel> products,
    required bool isAvailable,
  }) async {
    int menuOptionsUpdated = 0;
    int productOptionsUpdated = 0;
    int productsUpdated = 0;

    final targets = products.where((p) => p.isAvailable != isAvailable).toList();
    for (final product in targets) {
      final res = await setProductAvailability(
        restaurantId: restaurantId,
        restaurantName: restaurantName,
        product: product,
        isAvailable: isAvailable,
      );
      menuOptionsUpdated += res.menuOptionsUpdated;
      productOptionsUpdated += res.productOptionsUpdated;
      productsUpdated += res.productsUpdated;
    }

    return InventoryToggleResult(
      menuOptionsUpdated: menuOptionsUpdated,
      productOptionsUpdated: productOptionsUpdated,
      productsUpdated: productsUpdated,
    );
  }

  /// Synchronise toutes les options (types de menus + options de plats) et produits directs
  /// d'un restaurant avec `inventory_items` :
  /// - Déduplique les `inventory_items` de même nom normalisé (priorité à la rupture)
  /// - Crée les articles manquants
  /// - Lie et auto-répare les options et produits orphelins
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
    final Map<String, String> duplicateRedirect = {};
    final List<DocumentReference<Map<String, dynamic>>> duplicateDeletes = [];
    final pendingInvUpdates = <({
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> data,
    })>[];
    int mergedDuplicates = 0;

    for (final doc in invSnap.docs) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      final item = InventoryItemModel.fromJson(data);
      final norm = InventorySyncHelper.normalizeName(item.name);

      if (norm.isNotEmpty && byNormName.containsKey(norm)) {
        final keeper = byNormName[norm]!;
        // Si l'un des deux doublons est en rupture, conserver la rupture
        if (keeper.isAvailable && !item.isAvailable) {
          final updatedKeeper = InventoryItemModel(
            id: keeper.id,
            restaurantId: keeper.restaurantId,
            name: keeper.name,
            isAvailable: false,
            stockCount: keeper.stockCount,
          );
          byId[keeper.id] = updatedKeeper;
          byNormName[norm] = updatedKeeper;
          pendingInvUpdates.add((
            ref: _db.collection('inventory_items').doc(keeper.id),
            data: {'isAvailable': false},
          ));
        }
        duplicateRedirect[doc.id] = keeper.id;
        duplicateDeletes.add(doc.reference);
        mergedDuplicates++;
        continue;
      }

      byId[doc.id] = item;
      if (norm.isNotEmpty) {
        byNormName[norm] = item;
      }
    }

    int createdItems = 0;
    int linkedMenuOptions = 0;
    int linkedProductOptions = 0;
    int linkedDirectProducts = 0;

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
      var currentLinked = opt.linkedInventoryItemId?.trim() ?? '';
      if (duplicateRedirect.containsKey(currentLinked)) {
        currentLinked = duplicateRedirect[currentLinked]!;
      }

      if (currentLinked.isNotEmpty && byId.containsKey(currentLinked)) {
        final existing = byId[currentLinked]!;
        if (InventorySyncHelper.normalizeName(existing.name) == normName) {
          if (opt.linkedInventoryItemId != existing.id ||
              opt.isAvailable != existing.isAvailable) {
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

    // 2. Synchroniser les options et liens directs de tous les produits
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

      bool directChanged = false;
      bool nextDirectAvail = product.isAvailable;
      String? nextDirectLink = product.linkedInventoryItemId;
      if (nextDirectLink != null && duplicateRedirect.containsKey(nextDirectLink)) {
        nextDirectLink = duplicateRedirect[nextDirectLink];
      }

      final normProdName = InventorySyncHelper.normalizeName(product.name);
      InventoryItemModel? matchedInv;
      if (nextDirectLink != null && byId.containsKey(nextDirectLink)) {
        matchedInv = byId[nextDirectLink];
      } else if (normProdName.isNotEmpty && byNormName.containsKey(normProdName)) {
        matchedInv = byNormName[normProdName];
      }

      if (matchedInv != null) {
        if (product.linkedInventoryItemId != matchedInv.id ||
            product.isAvailable != matchedInv.isAvailable) {
          nextDirectLink = matchedInv.id;
          nextDirectAvail = matchedInv.isAvailable;
          directChanged = true;
          linkedDirectProducts++;
        }
      }

      if (prodChanged || directChanged) {
        pendingProductUpdates.add((
          ref: pDoc.reference,
          data: {
            if (prodChanged)
              'modifierGroups': nextGroups.map((e) => e.toJson()).toList(),
            if (directChanged) 'isAvailable': nextDirectAvail,
            if (directChanged) 'linkedInventoryItemId': nextDirectLink,
          },
        ));
      }
    }

    if (pendingInvUpdates.isNotEmpty) {
      await _commitChunkedUpdates(pendingInvUpdates);
    }

    if (pendingNewItems.isNotEmpty) {
      await _commitChunkedUpdates(pendingNewItems, isSet: true);
    }

    if (duplicateDeletes.isNotEmpty) {
      await _commitChunkedDeletes(duplicateDeletes);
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
      mergedDuplicates: mergedDuplicates,
      linkedMenuOptions: linkedMenuOptions,
      linkedProductOptions: linkedProductOptions,
      linkedDirectProducts: linkedDirectProducts,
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
