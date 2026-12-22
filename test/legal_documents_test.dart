import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

void main() {
  group('LegalDocumentsConfig Tests', () {
    test('defaults contains all 4 tabs and exact OpenFood structure', () {
      final defaults = LegalDocumentsConfig.defaults;
      expect(LegalDocumentsConfig.firestoreDocId, 'app_legal_documents');
      expect(defaults.version, '1.0');
      expect(defaults.cguSections.length, 4);
      expect(defaults.refundSections.length, 4);
      expect(defaults.subscriptionPlans.length, 3);
      expect(defaults.mentionsSections.length, 2);
      expect(defaults.cguSections.any((s) => s.isWarning), isTrue);
      expect(defaults.subscriptionPlans.any((p) => p.isPopular), isTrue);
    });

    test('toJson/fromJson round-trip preserves all custom fields', () {
      final date = DateTime.utc(2026, 12, 22, 14, 30);
      final original = LegalDocumentsConfig(
        version: '2.1',
        updatedAt: date,
        updatedBy: 'admin@openfood.fr',
        cguHeaderTitle: 'CGU Custom',
        cguSections: const [
          LegalSectionItem(
            id: 'c1',
            title: 'Article unique',
            content: 'Texte personnalisé',
            isWarning: true,
          ),
        ],
        refundHeaderTitle: 'Remboursements Custom',
        refundSections: const [],
        subscriptionsHeaderTitle: 'Abonnements Custom',
        subscriptionPlans: const [
          LegalSubscriptionPlanItem(
            id: 'p1',
            title: 'OpenFood VIP',
            price: '12,99 €',
            periodLabel: '/an',
            accentColorHex: '#22C55E',
            isPopular: true,
            features: ['Livraison illimitée', 'Support prioritaire'],
          ),
        ],
        subscriptionsNote: 'Sans engagement',
        mentionsHeaderTitle: 'Mentions Custom',
        mentionsSections: const [
          LegalSectionItem(
            id: 'm1',
            title: 'Éditeur',
            content: 'N2D SAS',
          ),
        ],
      );

      final roundTrip = LegalDocumentsConfig.fromJson(original.toJson());
      expect(roundTrip.version, '2.1');
      expect(roundTrip.updatedAt, date);
      expect(roundTrip.updatedBy, 'admin@openfood.fr');
      expect(roundTrip.cguHeaderTitle, 'CGU Custom');
      expect(roundTrip.cguSections.length, 1);
      expect(roundTrip.cguSections.first.isWarning, isTrue);
      // Empty list explicitly persisted stays empty
      expect(roundTrip.refundSections, isEmpty);
      expect(roundTrip.subscriptionsHeaderTitle, 'Abonnements Custom');
      expect(roundTrip.subscriptionPlans.single.periodLabel, '/an');
      expect(roundTrip.subscriptionPlans.single.accentColorHex, '#22C55E');
      expect(roundTrip.subscriptionPlans.single.features.length, 2);
      expect(roundTrip.subscriptionsNote, 'Sans engagement');
      expect(roundTrip.mentionsSections.single.content, 'N2D SAS');
    });

    test('fromJson falls back cleanly to defaults for null or partial json', () {
      final fromNull = LegalDocumentsConfig.fromJson(null);
      expect(fromNull.cguSections.length, 4);
      expect(fromNull.subscriptionPlans.length, 3);

      final partial = LegalDocumentsConfig.fromJson({
        'version': '1.2',
        'cguHeaderTitle': 'Nouveau titre CGU',
      });
      expect(partial.version, '1.2');
      expect(partial.cguHeaderTitle, 'Nouveau titre CGU');
      expect(partial.cguSections.length, 4);
      expect(partial.refundSections.length, 4);
      expect(partial.mentionsSections.length, 2);
    });
  });
}
