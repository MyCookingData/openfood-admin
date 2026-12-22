import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

void main() {
  group('RestaurantPlanModel & Helper', () {
    test('defaultStarterPlans returns 3 valid editable plans', () {
      final starters = RestaurantPlanModel.defaultStarterPlans();
      expect(starters.length, 3);
      expect(starters.map((p) => p.id), containsAll(['standard', 'pro', 'premium']));
      expect(starters.where((p) => p.isDefault).length, 1);
      expect(starters.first.platformCommissionPercent, 22.0);
    });

    test('toJson/fromJson roundtrip preserves all modular fields', () {
      const original = RestaurantPlanModel(
        id: 'vip_gold',
        name: 'VIP Gold',
        description: 'Partenaire exclusif',
        badgeLabel: 'VIP',
        badgeColorHex: '#F59E0B',
        badgeIconKey: PlanBadgeIcons.diamond,
        sortOrder: 3,
        isActive: true,
        isDefault: false,
        feeShareMode: FeeShareModes.commission,
        platformCommissionPercent: 8.5,
        platformCommissionFixed: 0.30,
        stripeFeeMode: StripeFeeModes.split50,
        restaurantReceivesDeliveryFee: true,
        monthlySubscriptionPrice: 129.0,
        billingCycle: PlanBillingCycles.monthly,
        highlightPriority: 80,
        featuredInApp: true,
        communicationLevel: 'Premium+',
        communicationPostsPerMonth: 6,
        communicationPushPerMonth: 3,
        communicationDetails: 'Campagne dédiée mensuelle',
        customPerks: ['Account manager', 'Shooting photo'],
      );

      final parsed = RestaurantPlanModel.fromJson(original.toJson());
      expect(parsed.id, 'vip_gold');
      expect(parsed.displayBadgeLabel, 'VIP');
      expect(parsed.badgeColorHex, '#F59E0B');
      expect(parsed.badgeIconKey, PlanBadgeIcons.diamond);
      expect(parsed.platformCommissionPercent, 8.5);
      expect(parsed.platformCommissionFixed, 0.30);
      expect(parsed.stripeFeeMode, StripeFeeModes.split50);
      expect(parsed.restaurantReceivesDeliveryFee, true);
      expect(parsed.monthlySubscriptionPrice, 129.0);
      expect(parsed.highlightPriority, 80);
      expect(parsed.featuredInApp, true);
      expect(parsed.communicationPostsPerMonth, 6);
      expect(parsed.communicationPushPerMonth, 3);
      expect(parsed.customPerks, ['Account manager', 'Shooting photo']);
    });

    test('parseHexColorInt handles valid and invalid strings', () {
      expect(RestaurantPlanHelper.parseHexColorInt('#10B981'), 0xFF10B981);
      expect(RestaurantPlanHelper.parseHexColorInt('3B82F6'), 0xFF3B82F6);
      expect(
        RestaurantPlanHelper.parseHexColorInt('invalid', fallback: 0xFFABCDEF),
        0xFFABCDEF,
      );
    });

    test('formatValidityFr handles infinite, future, soon and expired dates', () {
      final now = DateTime(2026, 6, 15, 12, 0);
      expect(
        RestaurantPlanHelper.formatValidityFr(
          durationType: PlanDurationTypes.infinite,
          now: now,
        ),
        'Durée infinie',
      );
      expect(
        RestaurantPlanHelper.formatValidityFr(
          durationType: PlanDurationTypes.untilDate,
          expiresAt: DateTime(2026, 8, 31, 23, 59),
          now: now,
        ),
        "Jusqu'au 31/08/2026",
      );
      expect(
        RestaurantPlanHelper.formatValidityFr(
          durationType: PlanDurationTypes.untilDate,
          expiresAt: DateTime(2026, 6, 18, 23, 59),
          now: now,
        ),
        'Expire dans 3 j (18/06/2026)',
      );
      expect(
        RestaurantPlanHelper.formatValidityFr(
          durationType: PlanDurationTypes.untilDate,
          expiresAt: DateTime(2026, 6, 10, 23, 59),
          now: now,
        ),
        'Expiré le 10/06/2026',
      );
    });

    test('monthlyEquivalent converts yearly billing cycle accurately', () {
      expect(
        RestaurantPlanHelper.monthlyEquivalent(120.0, PlanBillingCycles.yearly),
        10.0,
      );
      expect(
        RestaurantPlanHelper.monthlyEquivalent(49.0, PlanBillingCycles.monthly),
        49.0,
      );
    });
  });

  group('RestaurantModel effective plan behavior', () {
    test('infinite plan keeps active fees, priority and featured flag', () {
      final resto = RestaurantModel.fromJson({
        'id': 'r1',
        'name': 'Bistro',
        'feeShareMode': FeeShareModes.commission,
        'platformCommissionPercent': 12.0,
        'platformCommissionFixed': 0.25,
        'stripeFeeMode': StripeFeeModes.platform,
        'planId': 'pro',
        'planName': 'Pro',
        'planBadgeLabel': 'Pro',
        'planDurationType': PlanDurationTypes.infinite,
        'planHighlightPriority': 40,
        'planFeaturedInApp': true,
        'planFallbackCommissionPercent': 22.0,
      });

      expect(resto.isPlanExpired, false);
      expect(resto.effectiveFeeShareRule.platformCommissionPercent, 12.0);
      expect(resto.effectiveFeeShareRule.platformCommissionFixed, 0.25);
      expect(resto.effectiveHighlightPriority, 40);
      expect(resto.effectiveFeaturedInApp, true);
    });

    test('active until_date plan stays active before expiration', () {
      final now = DateTime(2026, 6, 15);
      final resto = RestaurantModel.fromJson({
        'id': 'r2',
        'name': 'Pizza',
        'feeShareMode': FeeShareModes.commission,
        'platformCommissionPercent': 10.0,
        'planId': 'premium',
        'planDurationType': PlanDurationTypes.untilDate,
        'planExpiresAt': Timestamp.fromDate(DateTime(2026, 7, 1, 23, 59, 59)),
        'planHighlightPriority': 50,
        'planFeaturedInApp': true,
        'planFallbackCommissionPercent': 22.0,
      });

      expect(resto.isPlanExpiredAt(now), false);
      expect(resto.effectiveFeeShareRuleAt(now).platformCommissionPercent, 10.0);
      expect(resto.effectiveHighlightPriorityAt(now), 50);
      expect(resto.effectiveFeaturedInAppAt(now), true);
    });

    test('expired until_date plan falls back to standard rule and disables boost', () {
      final now = DateTime(2026, 8, 1);
      final resto = RestaurantModel.fromJson({
        'id': 'r3',
        'name': 'Sushi',
        'feeShareMode': FeeShareModes.commission,
        'platformCommissionPercent': 10.0,
        'platformCommissionFixed': 0.50,
        'stripeFeeMode': StripeFeeModes.platform,
        'planId': 'premium',
        'planName': 'Premium',
        'planDurationType': PlanDurationTypes.untilDate,
        'planExpiresAt': Timestamp.fromDate(DateTime(2026, 7, 1, 23, 59, 59)),
        'planHighlightPriority': 50,
        'planFeaturedInApp': true,
        'planFallbackFeeShareMode': FeeShareModes.commission,
        'planFallbackCommissionPercent': 22.0,
        'planFallbackCommissionFixed': 0.0,
        'planFallbackStripeFeeMode': StripeFeeModes.split50,
        'planFallbackReceivesDeliveryFee': false,
      });

      expect(resto.isPlanExpiredAt(now), true);
      expect(resto.effectiveFeeShareRuleAt(now).platformCommissionPercent, 22.0);
      expect(resto.effectiveFeeShareRuleAt(now).platformCommissionFixed, 0.0);
      expect(resto.effectiveFeeShareRuleAt(now).stripeFeeMode, StripeFeeModes.split50);
      expect(resto.effectiveHighlightPriorityAt(now), 0);
      expect(resto.effectiveFeaturedInAppAt(now), false);
    });
  });
}
