import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_admin/services/home_featured_helper.dart';
import 'package:openfood_models/openfood_models.dart';

ProductModel _makeProduct({
  required String id,
  required String name,
  String restaurantId = 'resto-1',
  String? restaurantName = 'QG StreetFood',
  String category = 'Burgers',
  String description = '',
  bool isAvailable = true,
  bool isFeatured = false,
  int? featuredOrder,
  bool isHomeFeatured = false,
  int? homeFeaturedOrder,
  List<ProductMenuOptionConfig> menuConfigs = const [],
}) {
  return ProductModel(
    id: id,
    restaurantId: restaurantId,
    restaurantName: restaurantName,
    category: category,
    name: name,
    description: description,
    image: 'https://example.com/$id.jpg',
    priceHT: 10.0,
    vatRate: 2.1,
    isAvailable: isAvailable,
    isFeatured: isFeatured,
    featuredOrder: featuredOrder,
    isHomeFeatured: isHomeFeatured,
    homeFeaturedOrder: homeFeaturedOrder,
    menuConfigs: menuConfigs,
  );
}

void main() {
  group('ProductModel decoupling (restaurant vs home featured)', () {
    test('toJson/fromJson preserves both featured flags and orders independently', () {
      final product = _makeProduct(
        id: 'p1',
        name: 'Big Beef',
        isFeatured: true,
        featuredOrder: 3,
        isHomeFeatured: false,
      );

      final json = product.toJson();
      expect(json['isFeatured'], true);
      expect(json['featuredOrder'], 3);
      expect(json['isHomeFeatured'], false);
      expect(json.containsKey('homeFeaturedOrder'), false);

      final restored = ProductModel.fromJson(json);
      expect(restored.isFeatured, true);
      expect(restored.featuredOrder, 3);
      expect(restored.isHomeFeatured, false);
      expect(restored.homeFeaturedOrder, isNull);

      final homeOnly = _makeProduct(
        id: 'p2',
        name: 'Tasty Crousty',
        isFeatured: false,
        isHomeFeatured: true,
        homeFeaturedOrder: 0,
      );
      final homeJson = homeOnly.toJson();
      expect(homeJson['isFeatured'], false);
      expect(homeJson.containsKey('featuredOrder'), false);
      expect(homeJson['isHomeFeatured'], true);
      expect(homeJson['homeFeaturedOrder'], 0);

      final restoredHome = ProductModel.fromJson(homeJson);
      expect(restoredHome.isFeatured, false);
      expect(restoredHome.isHomeFeatured, true);
      expect(restoredHome.homeFeaturedOrder, 0);
    });

    test('copyWith clearHomeFeaturedOrder clears only home order', () {
      final p = _makeProduct(
        id: 'p1',
        name: 'Wrap XL',
        isFeatured: true,
        featuredOrder: 2,
        isHomeFeatured: true,
        homeFeaturedOrder: 1,
      );

      final updated = p.copyWith(
        isHomeFeatured: false,
        clearHomeFeaturedOrder: true,
      );

      expect(updated.isFeatured, true);
      expect(updated.featuredOrder, 2);
      expect(updated.isHomeFeatured, false);
      expect(updated.homeFeaturedOrder, isNull);
    });

    test('fromJson defaults isHomeFeatured to false on legacy docs', () {
      final legacy = ProductModel.fromJson({
        'id': 'legacy-1',
        'restaurantId': 'r1',
        'category': 'Pizzas',
        'name': 'Texane',
        'priceHT': 12.0,
        'isFeatured': true,
      });

      expect(legacy.isFeatured, true);
      expect(legacy.isHomeFeatured, false);
      expect(legacy.homeFeaturedOrder, isNull);
    });
  });

  group('ProductBadgeHelper sorting, nextOrder & dedupe', () {
    test('sortHomeFeaturedProducts sorts by homeFeaturedOrder then name then id', () {
      final list = [
        _makeProduct(id: 'c', name: 'Zebra', isHomeFeatured: true),
        _makeProduct(id: 'b', name: 'Beta', isHomeFeatured: true, homeFeaturedOrder: 1),
        _makeProduct(id: 'a', name: 'Alpha', isHomeFeatured: true, homeFeaturedOrder: 1),
        _makeProduct(id: 'd', name: 'First', isHomeFeatured: true, homeFeaturedOrder: 0, featuredOrder: 99),
      ];

      final sorted = ProductBadgeHelper.sortHomeFeaturedProducts(list);
      expect(sorted.map((p) => p.id).toList(), ['d', 'a', 'b', 'c']);
    });

    test('sortRestaurantFeaturedProducts ignores homeFeaturedOrder', () {
      final list = [
        _makeProduct(id: '1', name: 'Second', isFeatured: true, featuredOrder: 2, homeFeaturedOrder: 0),
        _makeProduct(id: '2', name: 'First', isFeatured: true, featuredOrder: 1, homeFeaturedOrder: 5),
        _makeProduct(id: '3', name: 'Unordered', isFeatured: true),
      ];

      final sorted = ProductBadgeHelper.sortRestaurantFeaturedProducts(list);
      expect(sorted.map((p) => p.id).toList(), ['2', '1', '3']);
    });

    test('nextHomeFeaturedOrder handles empty, ordered and unordered lists', () {
      expect(ProductBadgeHelper.nextHomeFeaturedOrder(const []), 0);
      expect(
        ProductBadgeHelper.nextHomeFeaturedOrder([
          _makeProduct(id: 'a', name: 'A', isHomeFeatured: true, homeFeaturedOrder: 0),
          _makeProduct(id: 'b', name: 'B', isHomeFeatured: true, homeFeaturedOrder: 4),
        ]),
        5,
      );
      expect(
        ProductBadgeHelper.nextHomeFeaturedOrder([
          _makeProduct(id: 'a', name: 'A', isHomeFeatured: true),
          _makeProduct(id: 'b', name: 'B', isHomeFeatured: true),
        ]),
        2,
      );
    });

    test('deduplicateProducts prefers isHomeFeatured over isFeatured only', () {
      final restoOnly = _makeProduct(
        id: 'p-resto',
        name: 'Double Merguez',
        isFeatured: true,
        isHomeFeatured: false,
      );
      final homeFeatured = _makeProduct(
        id: 'p-home',
        name: 'Double Merguez',
        isFeatured: false,
        isHomeFeatured: true,
      );

      final deduped = ProductBadgeHelper.deduplicateProducts([restoOnly, homeFeatured]);
      expect(deduped.length, 1);
      expect(deduped.single.id, 'p-home');
    });
  });

  group('HomeFeaturedHelper', () {
    test('isEffectivelyVisibleOnHome checks flag, availability and hidden restaurant', () {
      final hidden = {'hidden-r'};
      expect(
        HomeFeaturedHelper.isEffectivelyVisibleOnHome(
          _makeProduct(id: '1', name: 'OK', restaurantId: 'r1', isHomeFeatured: true, isAvailable: true),
          hidden,
        ),
        true,
      );
      expect(
        HomeFeaturedHelper.isEffectivelyVisibleOnHome(
          _makeProduct(id: '2', name: 'Not home', restaurantId: 'r1', isFeatured: true, isHomeFeatured: false),
          hidden,
        ),
        false,
      );
      expect(
        HomeFeaturedHelper.isEffectivelyVisibleOnHome(
          _makeProduct(id: '3', name: 'OOS', restaurantId: 'r1', isHomeFeatured: true, isAvailable: false),
          hidden,
        ),
        false,
      );
      expect(
        HomeFeaturedHelper.isEffectivelyVisibleOnHome(
          _makeProduct(id: '4', name: 'Hidden', restaurantId: 'hidden-r', isHomeFeatured: true, isAvailable: true),
          hidden,
        ),
        false,
      );
    });

    test('buildReorderOrderMap assigns sequential 0..N-1 indices', () {
      final ordered = [
        _makeProduct(id: 'x', name: 'X'),
        _makeProduct(id: 'y', name: 'Y'),
        _makeProduct(id: 'z', name: 'Z'),
      ];
      expect(
        HomeFeaturedHelper.buildReorderOrderMap(ordered),
        {'x': 0, 'y': 1, 'z': 2},
      );
    });

    test('filterCatalog filters by query, restaurantId and quick filter', () {
      final products = [
        _makeProduct(
          id: 'p1',
          name: 'Big Beef',
          restaurantId: 'r1',
          restaurantName: 'QG StreetFood',
          category: 'Burgers',
          isAvailable: true,
          isFeatured: true,
          isHomeFeatured: true,
          homeFeaturedOrder: 0,
        ),
        _makeProduct(
          id: 'p2',
          name: 'Texane',
          restaurantId: 'r2',
          restaurantName: 'Remy Pizza',
          category: 'Pizzas',
          description: 'Barbecue',
          isAvailable: false,
          isFeatured: true,
          isHomeFeatured: false,
        ),
        _makeProduct(
          id: 'p3',
          name: 'Wrap XL',
          restaurantId: 'r1',
          restaurantName: 'QG StreetFood',
          category: 'Wraps',
          isAvailable: true,
          isFeatured: false,
          isHomeFeatured: false,
        ),
      ];

      final names = {'r1': 'QG StreetFood', 'r2': 'Rémy Pizza'};

      expect(
        HomeFeaturedHelper.filterCatalog(
          products: products,
          query: 'barbecue',
          restaurantNamesById: names,
        ).map((p) => p.id),
        ['p2'],
      );
      expect(
        HomeFeaturedHelper.filterCatalog(
          products: products,
          restaurantId: 'r1',
          filter: HomeFeaturedCatalogFilter.homeFeaturedOnly,
          restaurantNamesById: names,
        ).map((p) => p.id),
        ['p1'],
      );
      expect(
        HomeFeaturedHelper.filterCatalog(
          products: products,
          filter: HomeFeaturedCatalogFilter.restaurantFeaturedOnly,
          restaurantNamesById: names,
        ).map((p) => p.id),
        ['p1', 'p2'],
      );
      expect(
        HomeFeaturedHelper.filterCatalog(
          products: products,
          filter: HomeFeaturedCatalogFilter.availableOnly,
          restaurantNamesById: names,
        ).map((p) => p.id),
        ['p1', 'p3'],
      );
      expect(
        HomeFeaturedHelper.buildHomePositionMap(products),
        {'p1': 1},
      );
    });
  });
}
