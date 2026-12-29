import 'package:openfood_models/openfood_models.dart';

enum HomeFeaturedCatalogFilter {
  all,
  availableOnly,
  homeFeaturedOnly,
  restaurantFeaturedOnly,
}

class HomeFeaturedHelper {
  const HomeFeaturedHelper._();

  /// Indique si un produit sera effectivement visible dans la section « À la une »
  /// de la page d'accueil mobile (sélectionné par l'admin, en stock, et son
  /// restaurant n'est pas masqué).
  static bool isEffectivelyVisibleOnHome(
    ProductModel product,
    Set<String> hiddenRestaurantIds,
  ) {
    return product.isHomeFeatured &&
        product.isAvailable &&
        !hiddenRestaurantIds.contains(product.restaurantId);
  }

  /// Construit la map `{productId: index}` (0..N-1) pour enregistrer un nouvel
  /// ordre d'affichage dans Firestore via un WriteBatch.
  static Map<String, int> buildReorderOrderMap(List<ProductModel> ordered) {
    final map = <String, int>{};
    for (var i = 0; i < ordered.length; i++) {
      final id = ordered[i].id.trim();
      if (id.isNotEmpty) {
        map[id] = i;
      }
    }
    return map;
  }

  /// Filtre le catalogue complet selon la recherche texte, le restaurant
  /// sélectionné et le filtre rapide.
  static List<ProductModel> filterCatalog({
    required Iterable<ProductModel> products,
    String query = '',
    String? restaurantId,
    HomeFeaturedCatalogFilter filter = HomeFeaturedCatalogFilter.all,
    Map<String, String> restaurantNamesById = const {},
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    final selectedResto = restaurantId?.trim();

    final filtered = products.where((product) {
      if (selectedResto != null &&
          selectedResto.isNotEmpty &&
          product.restaurantId != selectedResto) {
        return false;
      }

      final filterMatch = switch (filter) {
        HomeFeaturedCatalogFilter.all => true,
        HomeFeaturedCatalogFilter.availableOnly => product.isAvailable,
        HomeFeaturedCatalogFilter.homeFeaturedOnly => product.isHomeFeatured,
        HomeFeaturedCatalogFilter.restaurantFeaturedOnly => product.isFeatured,
      };
      if (!filterMatch) return false;

      if (normalizedQuery.isEmpty) return true;

      final resolvedRestoName = (restaurantNamesById[product.restaurantId] ??
              product.restaurantName ??
              '')
          .toLowerCase();
      return product.name.toLowerCase().contains(normalizedQuery) ||
          product.description.toLowerCase().contains(normalizedQuery) ||
          product.category.toLowerCase().contains(normalizedQuery) ||
          resolvedRestoName.contains(normalizedQuery);
    }).toList();

    filtered.sort((a, b) {
      final restoA = (restaurantNamesById[a.restaurantId] ??
              a.restaurantName ??
              a.restaurantId)
          .toLowerCase();
      final restoB = (restaurantNamesById[b.restaurantId] ??
              b.restaurantName ??
              b.restaurantId)
          .toLowerCase();
      final restoCmp = restoA.compareTo(restoB);
      if (restoCmp != 0) return restoCmp;
      final catCmp = a.category.toLowerCase().compareTo(b.category.toLowerCase());
      if (catCmp != 0) return catCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return filtered;
  }

  /// Retourne une map `{productId: position (1-indexed)}` des plats actuellement
  /// affichés sur la page d'accueil.
  static Map<String, int> buildHomePositionMap(
    Iterable<ProductModel> homeFeaturedProducts,
  ) {
    final sorted = ProductBadgeHelper.sortHomeFeaturedProducts(
      homeFeaturedProducts.where((p) => p.isHomeFeatured),
    );
    final positions = <String, int>{};
    for (var i = 0; i < sorted.length; i++) {
      positions[sorted[i].id] = i + 1;
    }
    return positions;
  }
}
