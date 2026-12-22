import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';

class RestaurantPlansService {
  static const String collectionName = 'restaurant_plans';

  static CollectionReference<Map<String, dynamic>> get _col =>
      FirebaseFirestore.instance.collection(collectionName);

  static Stream<List<RestaurantPlanModel>> watchPlans() {
    return _col.snapshots().map((snap) {
      final list = snap.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return RestaurantPlanModel.fromJson(data);
      }).toList();
      list.sort((a, b) {
        final cmpOrder = a.sortOrder.compareTo(b.sortOrder);
        if (cmpOrder != 0) return cmpOrder;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return list;
    });
  }

  static Future<List<RestaurantPlanModel>> fetchPlansOnce() async {
    final snap = await _col.get();
    final list = snap.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return RestaurantPlanModel.fromJson(data);
    }).toList();
    list.sort((a, b) {
      final cmpOrder = a.sortOrder.compareTo(b.sortOrder);
      if (cmpOrder != 0) return cmpOrder;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  static String slugifyPlanId(String name) {
    final cleaned = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[àáâãäå]'), 'a')
        .replaceAll(RegExp(r'[èéêë]'), 'e')
        .replaceAll(RegExp(r'[ìíîï]'), 'i')
        .replaceAll(RegExp(r'[òóôõö]'), 'o')
        .replaceAll(RegExp(r'[ùúûü]'), 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) {
      return 'palier_${DateTime.now().millisecondsSinceEpoch}';
    }
    return cleaned;
  }

  /// Creates or updates a plan. Optionally propagates template & fee fields to all
  /// restaurants currently assigned to this plan while preserving each restaurant's
  /// durationType / startedAt / expiresAt settings.
  static Future<int> savePlan(
    RestaurantPlanModel plan, {
    bool isNew = false,
    bool propagateToAssignedRestaurants = false,
  }) async {
    final docId = plan.id.trim().isNotEmpty
        ? plan.id.trim()
        : (isNew ? slugifyPlanId(plan.name) : slugifyPlanId(plan.name));

    String finalDocId = docId;
    if (isNew) {
      final existing = await _col.doc(docId).get();
      if (existing.exists) {
        finalDocId = '${docId}_${DateTime.now().millisecondsSinceEpoch % 10000}';
      }
    }

    final savedPlan = plan.copyWith(id: finalDocId, updatedAt: DateTime.now());
    final payload = savedPlan.toJson(includeUpdatedAt: false)
      ..['updatedAt'] = FieldValue.serverTimestamp();

    final batch = FirebaseFirestore.instance.batch();
    if (savedPlan.isDefault) {
      final allSnap = await _col.get();
      for (final d in allSnap.docs) {
        if (d.id != finalDocId && d.data()['isDefault'] == true) {
          batch.update(d.reference, {'isDefault': false});
        }
      }
    }

    batch.set(_col.doc(finalDocId), payload, SetOptions(merge: true));

    int propagatedCount = 0;
    if (propagateToAssignedRestaurants && !isNew) {
      final restosSnap = await FirebaseFirestore.instance
          .collection('restaurants')
          .where('planId', isEqualTo: finalDocId)
          .get();
      final templateFields = buildTemplatePropagationMap(savedPlan);
      for (final rDoc in restosSnap.docs) {
        batch.update(rDoc.reference, templateFields);
        propagatedCount++;
      }
    }

    await batch.commit();
    return propagatedCount;
  }

  static Future<void> setDefaultPlan(String planId) async {
    final snap = await _col.get();
    final batch = FirebaseFirestore.instance.batch();
    for (final d in snap.docs) {
      batch.update(d.reference, {'isDefault': d.id == planId});
    }
    await batch.commit();
  }

  static Future<void> seedDefaultPlans() async {
    final starters = RestaurantPlanModel.defaultStarterPlans();
    final batch = FirebaseFirestore.instance.batch();
    for (final plan in starters) {
      final payload = plan.toJson(includeUpdatedAt: false)
        ..['updatedAt'] = FieldValue.serverTimestamp();
      batch.set(_col.doc(plan.id), payload, SetOptions(merge: true));
    }
    await batch.commit();
  }

  static Future<int> countAssignedRestaurants(String planId) async {
    final snap = await FirebaseFirestore.instance
        .collection('restaurants')
        .where('planId', isEqualTo: planId)
        .get();
    return snap.docs.length;
  }

  static Future<void> deletePlan(
    String planId, {
    bool detachAssignedRestaurants = false,
  }) async {
    final batch = FirebaseFirestore.instance.batch();
    if (detachAssignedRestaurants) {
      final restosSnap = await FirebaseFirestore.instance
          .collection('restaurants')
          .where('planId', isEqualTo: planId)
          .get();
      for (final rDoc in restosSnap.docs) {
        batch.update(rDoc.reference, {
          'planId': null,
          'planName': null,
          'planBadgeLabel': null,
          'planBadgeColor': null,
          'planBadgeIcon': null,
          'planDurationType': PlanDurationTypes.infinite,
          'planExpiresAt': null,
          'planHighlightPriority': 0,
          'planFeaturedInApp': false,
        });
      }
    }
    batch.delete(_col.doc(planId));
    await batch.commit();
  }

  /// Fields copied to existing assigned restaurants when propagating plan edits.
  /// Intentionally excludes per-restaurant duration fields (`planDurationType`,
  /// `planStartedAt`, `planExpiresAt`).
  static Map<String, dynamic> buildTemplatePropagationMap(
    RestaurantPlanModel plan,
  ) {
    return {
      'planId': plan.id,
      'planName': plan.name.trim(),
      'planBadgeLabel': plan.displayBadgeLabel,
      'planBadgeColor': RestaurantPlanHelper.normalizeColorHex(plan.badgeColorHex),
      'planBadgeIcon': RestaurantPlanHelper.normalizeIconKey(plan.badgeIconKey),
      'planSubscriptionPrice': plan.monthlySubscriptionPrice,
      'planBillingCycle': RestaurantPlanHelper.normalizeBillingCycle(plan.billingCycle),
      'planHighlightPriority': plan.highlightPriority.clamp(0, 100),
      'planFeaturedInApp': plan.featuredInApp,
      'planCommunicationLevel': plan.communicationLevel.trim(),
      'planCommunicationPostsPerMonth': plan.communicationPostsPerMonth,
      'planCommunicationPushPerMonth': plan.communicationPushPerMonth,
      'planCommunicationDetails': plan.communicationDetails.trim(),
      'planCustomPerks': plan.customPerks,
      'feeShareMode': RestaurantFeeShareRule.normalizeMode(plan.feeShareMode),
      'platformCommissionPercent':
          RestaurantFeeShareRule.sanitizePercent(plan.platformCommissionPercent),
      'platformCommissionFixed':
          RestaurantFeeShareRule.sanitizeFixed(plan.platformCommissionFixed),
      'stripeFeeMode':
          RestaurantFeeShareRule.normalizeStripeFeeMode(plan.stripeFeeMode),
      'restaurantReceivesDeliveryFee': plan.restaurantReceivesDeliveryFee,
    };
  }

  /// Full assignment map written onto a `restaurants/{id}` document.
  static Map<String, dynamic> buildRestaurantPlanUpdateMap(
    RestaurantPlanModel? plan, {
    required String durationType,
    DateTime? startedAt,
    DateTime? expiresAt,
    required RestaurantFeeShareRule fallbackRule,
  }) {
    final normalizedDuration =
        RestaurantPlanHelper.normalizeDurationType(durationType);
    final effectiveExpiry = normalizedDuration == PlanDurationTypes.untilDate
        ? (expiresAt != null
            ? DateTime(expiresAt.year, expiresAt.month, expiresAt.day, 23, 59, 59)
            : null)
        : null;

    return {
      'planId': plan?.id,
      'planName': plan?.name.trim(),
      'planBadgeLabel': plan?.displayBadgeLabel,
      'planBadgeColor': plan != null
          ? RestaurantPlanHelper.normalizeColorHex(plan.badgeColorHex)
          : null,
      'planBadgeIcon': plan != null
          ? RestaurantPlanHelper.normalizeIconKey(plan.badgeIconKey)
          : null,
      'planSubscriptionPrice': plan?.monthlySubscriptionPrice ?? 0.0,
      'planBillingCycle': plan != null
          ? RestaurantPlanHelper.normalizeBillingCycle(plan.billingCycle)
          : PlanBillingCycles.monthly,
      'planDurationType': normalizedDuration,
      'planStartedAt':
          startedAt != null ? Timestamp.fromDate(startedAt) : null,
      'planExpiresAt':
          effectiveExpiry != null ? Timestamp.fromDate(effectiveExpiry) : null,
      'planHighlightPriority': plan?.highlightPriority.clamp(0, 100) ?? 0,
      'planFeaturedInApp': plan?.featuredInApp ?? false,
      'planCommunicationLevel': plan?.communicationLevel.trim() ?? '',
      'planCommunicationPostsPerMonth': plan?.communicationPostsPerMonth ?? 0,
      'planCommunicationPushPerMonth': plan?.communicationPushPerMonth ?? 0,
      'planCommunicationDetails': plan?.communicationDetails.trim() ?? '',
      'planCustomPerks': plan?.customPerks ?? const <String>[],
      'planFallbackFeeShareMode':
          RestaurantFeeShareRule.normalizeMode(fallbackRule.feeShareMode),
      'planFallbackCommissionPercent': RestaurantFeeShareRule.sanitizePercent(
        fallbackRule.platformCommissionPercent,
      ),
      'planFallbackCommissionFixed': RestaurantFeeShareRule.sanitizeFixed(
        fallbackRule.platformCommissionFixed,
      ),
      'planFallbackStripeFeeMode':
          RestaurantFeeShareRule.normalizeStripeFeeMode(
        fallbackRule.stripeFeeMode,
      ),
      'planFallbackReceivesDeliveryFee':
          fallbackRule.restaurantReceivesDeliveryFee,
    };
  }
}
