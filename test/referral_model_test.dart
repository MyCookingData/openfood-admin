import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

void main() {
  group('Referral Models Tests', () {
    test('ReferralConfigModel defaults match 15 EUR min and 2 EUR reward', () {
      const cfg = ReferralConfigModel.defaults;
      expect(ReferralConfigModel.firestoreDocId, 'referral_program');
      expect(cfg.isEnabled, isTrue);
      expect(cfg.minPurchaseAmount, 15.0);
      expect(cfg.rewardVoucherAmount, 2.0);
      expect(cfg.refereeRewardAmount, 0.0);
      expect(cfg.voucherMinOrderAmount, 0.0);
      expect(cfg.voucherValidityDays, 90);
      expect(cfg.maxRewardsPerReferrer, isNull);
      expect(cfg.triggerOnStatus, 'delivered');

      expect(cfg.isOrderAmountQualifying(14.99), isFalse);
      expect(cfg.isOrderAmountQualifying(15.00), isTrue);
      expect(cfg.isOrderAmountQualifying(25.00), isTrue);

      expect(cfg.isOrderStatusQualifying(0), isFalse);
      expect(cfg.isOrderStatusQualifying(1), isFalse);
      expect(cfg.isOrderStatusQualifying(2), isFalse);
      expect(cfg.isOrderStatusQualifying(3), isTrue);
      expect(cfg.isOrderStatusQualifying(4), isFalse);
    });

    test('ReferralConfigModel round-trip and accepted trigger', () {
      final date = DateTime.utc(2026, 12, 22, 16, 0);
      final original = ReferralConfigModel(
        isEnabled: true,
        minPurchaseAmount: 20.0,
        rewardVoucherAmount: 5.0,
        refereeRewardAmount: 3.0,
        voucherMinOrderAmount: 10.0,
        voucherValidityDays: 60,
        maxRewardsPerReferrer: 10,
        triggerOnStatus: 'accepted',
        updatedAt: date,
        updatedBy: 'admin@openfood.fr',
      );

      final roundTrip = ReferralConfigModel.fromJson(original.toJson());
      expect(roundTrip.minPurchaseAmount, 20.0);
      expect(roundTrip.rewardVoucherAmount, 5.0);
      expect(roundTrip.refereeRewardAmount, 3.0);
      expect(roundTrip.voucherMinOrderAmount, 10.0);
      expect(roundTrip.voucherValidityDays, 60);
      expect(roundTrip.maxRewardsPerReferrer, 10);
      expect(roundTrip.triggerOnStatus, 'accepted');
      expect(roundTrip.updatedAt, date);
      expect(roundTrip.isOrderStatusQualifying(1), isTrue);
      expect(roundTrip.isOrderStatusQualifying(2), isTrue);
      expect(roundTrip.isOrderStatusQualifying(3), isTrue);
      expect(roundTrip.isOrderStatusQualifying(4), isFalse);
      expect(
        ReferralConfigModel.normalizeReferralCode(' of-mar 4k9! '),
        'OF-MAR4K9',
      );
    });

    test('ReferralRecordModel and ReferralVoucherItem parse and compute usable state', () {
      final rec = ReferralRecordModel.fromJson({
        'referrerUid': 'u1',
        'referrerName': 'Marie',
        'referrerEmail': 'marie@test.fr',
        'referralCode': 'OF-MAR4K9',
        'refereeUid': 'u2',
        'refereeName': 'Paul',
        'refereeEmail': 'paul@test.fr',
        'status': 'rewarded',
        'qualifyingOrderId': 'ord_1',
        'qualifyingOrderAmount': 18.5,
        'minPurchaseAmount': 15.0,
        'rewardVoucherAmount': 2.0,
        'referrerPromoCode': 'PARRAIN-ABC123',
      });
      expect(rec.isRewarded, isTrue);
      expect(rec.isPending, isFalse);
      expect(rec.qualifyingOrderAmount, 18.5);
      expect(rec.referrerPromoCode, 'PARRAIN-ABC123');

      final usable = ReferralVoucherItem.fromJson({
        'promoId': 'ref_u2_referrer',
        'code': 'PARRAIN-ABC123',
        'value': 2.0,
        'isActive': true,
        'currentUses': 0,
        'maxUses': 1,
        'expirationDate': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
      });
      expect(usable.isUsable, isTrue);

      final used = ReferralVoucherItem.fromJson({
        'promoId': 'ref_u3_referrer',
        'code': 'PARRAIN-USED01',
        'value': 2.0,
        'isActive': true,
        'currentUses': 1,
        'maxUses': 1,
      });
      expect(used.isUsed, isTrue);
      expect(used.isUsable, isFalse);

      final expired = ReferralVoucherItem.fromJson({
        'promoId': 'ref_u4_referrer',
        'code': 'PARRAIN-OLD001',
        'value': 2.0,
        'isActive': true,
        'currentUses': 0,
        'maxUses': 1,
        'expirationDate': DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      });
      expect(expired.isExpired, isTrue);
      expect(expired.isUsable, isFalse);
    });
  });
}
