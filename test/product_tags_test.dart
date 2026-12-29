import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

ProductModel _makeTaggedProduct({
  required String id,
  required String name,
  String category = 'Burgers',
  bool isAvailable = true,
  List<String> tags = const [],
}) {
  return ProductModel(
    id: id,
    restaurantId: 'r1',
    category: category,
    name: name,
    description: '',
    image: '',
    priceHT: 10.0,
    isAvailable: isAvailable,
    tags: tags,
  );
}

void main() {
  group('ProductTagHelper', () {
    test('normalizeKey folds accents, strips # and collapses whitespace', () {
      expect(ProductTagHelper.normalizeKey('  #Viande   Hachée '), 'viande hachee');
      expect(ProductTagHelper.normalizeKey('SAUMON'), 'saumon');
      expect(ProductTagHelper.normalizeKey('Crème fraîche'), 'creme fraiche');
    });

    test('normalizeTags deduplicates case/accent-insensitively keeping first spelling', () {
      expect(
        ProductTagHelper.normalizeTags([
          'Saumon',
          '  #saumon  ',
          'Viande hachée',
          'viande hachee',
          '   ',
          'Avocat',
        ]),
        ['Saumon', 'Viande hachée', 'Avocat'],
      );
    });

    test('parseTagsInput splits on comma, semicolon, newline and #', () {
      expect(
        ProductTagHelper.parseTagsInput('saumon, Viande hachée; #avocat\nSaumon #Crème'),
        ['saumon', 'Viande hachée', 'avocat', 'Crème'],
      );
      expect(ProductTagHelper.parseTagsInput('   '), isEmpty);
    });

    test('productHasTag matches ignoring case and accents', () {
      final p = _makeTaggedProduct(
        id: 'p1',
        name: 'Poke Bowl',
        category: 'Bowls',
        tags: ['Saumon', 'Avocat', 'Viande hachée'],
      );
      expect(ProductTagHelper.productHasTag(p, 'saumon'), true);
      expect(ProductTagHelper.productHasTag(p, 'VIANDE HACHEE'), true);
      expect(ProductTagHelper.productHasTag(p, 'thon'), false);
    });

    test('productMatchesSearch matches name, category and tags without accents', () {
      final p = _makeTaggedProduct(
        id: 'p1',
        name: 'Big Beef',
        category: 'Burgers',
        tags: ['Viande hachée', 'Cheddar'],
      );
      expect(ProductTagHelper.productMatchesSearch(p, 'viande hachee'), true);
      expect(ProductTagHelper.productMatchesSearch(p, 'chedd'), true);
      expect(ProductTagHelper.productMatchesSearch(p, 'burger'), true);
      expect(ProductTagHelper.productMatchesSearch(p, 'big'), true);
      expect(ProductTagHelper.productMatchesSearch(p, 'saumon'), false);
    });

    test('collectDistinctTags returns sorted deduplicated tags across products', () {
      final products = [
        _makeTaggedProduct(id: '1', name: 'A', tags: ['Saumon', 'Avocat']),
        _makeTaggedProduct(id: '2', name: 'B', tags: ['viande hachée', 'saumon']),
        _makeTaggedProduct(id: '3', name: 'C', tags: ['Crème']),
      ];
      expect(
        ProductTagHelper.collectDistinctTags(products),
        ['Avocat', 'Crème', 'Saumon', 'viande hachée'],
      );
    });

    test('summarizeTags counts total, available and out-of-stock sorted by total desc', () {
      final products = [
        _makeTaggedProduct(id: '1', name: 'Sushi Saumon', isAvailable: true, tags: ['Saumon', 'Riz']),
        _makeTaggedProduct(id: '2', name: 'Poke Saumon', isAvailable: false, tags: ['saumon', 'Avocat']),
        _makeTaggedProduct(id: '3', name: 'Tartare Saumon', isAvailable: true, tags: ['Saumon']),
        _makeTaggedProduct(id: '4', name: 'Burger Classic', isAvailable: false, tags: ['Viande hachée']),
        _makeTaggedProduct(id: '5', name: 'Burger Double', isAvailable: true, tags: ['viande hachee']),
      ];

      final summary = ProductTagHelper.summarizeTags(products);
      expect(summary.map((s) => s.tag).toList(), ['Saumon', 'Viande hachée', 'Avocat', 'Riz']);
      expect(summary[0].totalCount, 3);
      expect(summary[0].availableCount, 2);
      expect(summary[0].outOfStockCount, 1);
      expect(summary[1].totalCount, 2);
      expect(summary[1].availableCount, 1);
      expect(summary[1].outOfStockCount, 1);
      expect(summary[2].totalCount, 1);
      expect(summary[2].outOfStockCount, 1);
    });
  });

  group('ProductModel tags serialization', () {
    test('toJson / fromJson / copyWith preserve normalized tags and default empty', () {
      final p = _makeTaggedProduct(
        id: 'p1',
        name: 'California Saumon',
        tags: ['Saumon', 'saumon', 'Avocat'],
      );
      final json = p.toJson();
      expect(json['tags'], ['Saumon', 'Avocat']);

      final restored = ProductModel.fromJson(json);
      expect(restored.tags, ['Saumon', 'Avocat']);

      final copied = restored.copyWith(tags: ['Thon', '#thon', 'Mangue']);
      expect(copied.tags, ['Thon', 'Mangue']);

      final legacy = ProductModel.fromJson({
        'id': 'legacy',
        'restaurantId': 'r1',
        'category': 'Pizzas',
        'name': 'Marguerite',
        'priceHT': 9.0,
      });
      expect(legacy.tags, isEmpty);

      final csvLegacy = ProductModel.fromJson({
        'id': 'csv',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'Classic',
        'priceHT': 10.0,
        'tags': 'viande hachée, cheddar; #Oignon',
      });
      expect(csvLegacy.tags, ['viande hachée', 'cheddar', 'Oignon']);
    });
  });
}
