import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';

class RestaurantSalesSummary {
  final int salesCount;
  final int totalOrdersCount;
  final int productsCount;

  const RestaurantSalesSummary({
    required this.salesCount,
    required this.totalOrdersCount,
    required this.productsCount,
  });

  bool get canDelete => salesCount == 0;
}

/// Service Admin pour la visibilité (désactivation/réactivation) et la suppression sécurisée d'un restaurant.
class RestaurantAdminService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Future<RestaurantSalesSummary> inspectRestaurantForDeletion(String restaurantId) async {
    final ordersSnap = await _firestore
        .collection('orders')
        .where('restaurantId', isEqualTo: restaurantId)
        .get();

    final productsSnap = await _firestore
        .collection('products')
        .where('restaurantId', isEqualTo: restaurantId)
        .get();

    final int salesCount = RestaurantModel.countSalesFromOrderMaps(
      ordersSnap.docs.map((doc) => doc.data()),
    );

    return RestaurantSalesSummary(
      salesCount: salesCount,
      totalOrdersCount: ordersSnap.docs.length,
      productsCount: productsSnap.docs.length,
    );
  }

  static Future<void> setRestaurantDisabled({
    required String restaurantId,
    required bool disabled,
  }) async {
    await _firestore.collection('restaurants').doc(restaurantId).set(
      {
        'isDisabled': disabled,
        'status': disabled ? RestaurantModel.hiddenStatus : 'actif',
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  /// Supprime définitivement un restaurant et ses données liées uniquement s'il n'a enregistré aucune vente.
  static Future<void> deleteRestaurantIfNoSales(String restaurantId) async {
    final summary = await inspectRestaurantForDeletion(restaurantId);
    if (!summary.canDelete) {
      throw Exception(
        'Suppression impossible : ce restaurant a déjà ${summary.salesCount} vente(s). '
        'Désactivez-le pour le cacher aux clients.',
      );
    }

    final List<void Function(WriteBatch batch)> operations = [];

    final productsSnap = await _firestore
        .collection('products')
        .where('restaurantId', isEqualTo: restaurantId)
        .get();
    for (final doc in productsSnap.docs) {
      operations.add((batch) => batch.delete(doc.reference));
    }

    final inventorySnap = await _firestore
        .collection('inventory')
        .where('restaurantId', isEqualTo: restaurantId)
        .get();
    for (final doc in inventorySnap.docs) {
      operations.add((batch) => batch.delete(doc.reference));
    }

    try {
      final legacyMenuSnap = await _firestore
          .collection('restaurants')
          .doc(restaurantId)
          .collection('menu')
          .get();
      for (final doc in legacyMenuSnap.docs) {
        operations.add((batch) => batch.delete(doc.reference));
      }
    } catch (_) {
      // Ignorer si la sous-collection legacy n'existe pas ou n'est pas accessible
    }

    final usersByRestoId = await _firestore
        .collection('users')
        .where('restaurantId', isEqualTo: restaurantId)
        .get();
    for (final doc in usersByRestoId.docs) {
      operations.add((batch) => batch.update(doc.reference, {'restaurantId': FieldValue.delete()}));
    }

    final usersByLegacyRestoId = await _firestore
        .collection('users')
        .where('restoId', isEqualTo: restaurantId)
        .get();
    for (final doc in usersByLegacyRestoId.docs) {
      operations.add((batch) => batch.update(doc.reference, {'restoId': FieldValue.delete()}));
    }

    operations.add((batch) => batch.delete(_firestore.collection('restaurants').doc(restaurantId)));

    const int chunkSize = 400;
    for (int i = 0; i < operations.length; i += chunkSize) {
      final batch = _firestore.batch();
      final end = (i + chunkSize < operations.length) ? i + chunkSize : operations.length;
      for (int j = i; j < end; j++) {
        operations[j](batch);
      }
      await batch.commit();
    }
  }
}
