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

  static Future<RestaurantPlanModel?> fetchDefaultPlan() async {
    final snap = await _col.where('isDefault', isEqualTo: true).get();
    final plans = snap.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return RestaurantPlanModel.fromJson(data);
    }).toList();
    return RestaurantPlanHelper.resolveDefaultPlan(plans);
  }

  /// Creates or updates a plan. Optionally propagates template & fee fields to all
  /// restaurants currently assigned to this plan while preserving each restaurant's
  /// durationType / startedAt / expiresAt settings, and/or to unassigned restaurants
  /// inheriting the default plan (`planId == null`).
  static Future<int> savePlan(
    RestaurantPlanModel plan, {
    bool isNew = false,
    bool propagateToAssignedRestaurants = false,
    bool propagateToUnassignedDefaultRestaurants = false,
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

    final updatedRestoIds = <String>{};
    if (propagateToAssignedRestaurants && !isNew) {
      final restosSnap = await FirebaseFirestore.instance
          .collection('restaurants')
          .where('planId', isEqualTo: finalDocId)
          .get();
      final templateFields = buildTemplatePropagationMap(savedPlan);
      for (final rDoc in restosSnap.docs) {
        batch.update(rDoc.reference, templateFields);
        updatedRestoIds.add(rDoc.id);
      }
    }

    if (savedPlan.isDefault && propagateToUnassignedDefaultRestaurants) {
      final allRestosSnap =
          await FirebaseFirestore.instance.collection('restaurants').get();
      final defaultFields = buildDefaultPlanUnassignedUpdateMap(savedPlan);
      for (final rDoc in allRestosSnap.docs) {
        if (updatedRestoIds.contains(rDoc.id)) continue;
        final rawPlanId = rDoc.data()['planId']?.toString().trim() ?? '';
        if (rawPlanId.isEmpty) {
          batch.update(rDoc.reference, defaultFields);
          updatedRestoIds.add(rDoc.id);
        }
      }
    }

    await batch.commit();
    return updatedRestoIds.length;
  }

  static Future<int> setDefaultPlan(
    String planId, {
    bool applyToUnassignedRestaurants = true,
  }) async {
    final snap = await _col.get();
    final batch = FirebaseFirestore.instance.batch();
    RestaurantPlanModel? chosenPlan;
    for (final d in snap.docs) {
      final isChosen = d.id == planId;
      batch.update(d.reference, {'isDefault': isChosen});
      if (isChosen) {
        final data = Map<String, dynamic>.from(d.data());
        data['id'] = d.id;
        data['isDefault'] = true;
        chosenPlan = RestaurantPlanModel.fromJson(data);
      }
    }

    int updatedCount = 0;
    if (applyToUnassignedRestaurants && chosenPlan != null) {
      final allRestosSnap =
          await FirebaseFirestore.instance.collection('restaurants').get();
      final defaultFields = buildDefaultPlanUnassignedUpdateMap(chosenPlan);
      for (final rDoc in allRestosSnap.docs) {
        final rawPlanId = rDoc.data()['planId']?.toString().trim() ?? '';
        if (rawPlanId.isEmpty) {
          batch.update(rDoc.reference, defaultFields);
          updatedCount++;
        }
      }
    }

    await batch.commit();
    return updatedCount;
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
      final otherPlansSnap = await _col.get();
      final otherPlans = otherPlansSnap.docs
          .where((d) => d.id != planId)
          .map((d) {
            final data = Map<String, dynamic>.from(d.data());
            data['id'] = d.id;
            return RestaurantPlanModel.fromJson(data);
          })
          .toList();
      final fallbackDefault = RestaurantPlanHelper.resolveDefaultPlan(otherPlans);

      final restosSnap = await FirebaseFirestore.instance
          .collection('restaurants')
          .where('planId', isEqualTo: planId)
          .get();
      final detachMap = fallbackDefault != null
          ? buildDefaultPlanUnassignedUpdateMap(fallbackDefault)
          : <String, dynamic>{
              'planId': null,
              'planName': null,
              'planBadgeLabel': null,
              'planBadgeColor': null,
              'planBadgeIcon': null,
              'planDurationType': PlanDurationTypes.infinite,
              'planExpiresAt': null,
              'planHighlightPriority': 0,
              'planFeaturedInApp': false,
            };
      for (final rDoc in restosSnap.docs) {
        batch.update(rDoc.reference, detachMap);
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

  /// Update map applied to restaurants with NO specific plan assigned (`planId: null`),
  /// keeping `planId: null` so they continue inheriting future edits or changes to the default plan.
  static Map<String, dynamic> buildDefaultPlanUnassignedUpdateMap(
    RestaurantPlanModel plan,
  ) {
    final rule = plan.feeShareRule;
    return {
      ...buildTemplatePropagationMap(plan),
      'planId': null,
      'planDurationType': PlanDurationTypes.infinite,
      'planExpiresAt': null,
      'planFallbackFeeShareMode':
          RestaurantFeeShareRule.normalizeMode(rule.feeShareMode),
      'planFallbackCommissionPercent':
          RestaurantFeeShareRule.sanitizePercent(rule.platformCommissionPercent),
      'planFallbackCommissionFixed':
          RestaurantFeeShareRule.sanitizeFixed(rule.platformCommissionFixed),
      'planFallbackStripeFeeMode':
          RestaurantFeeShareRule.normalizeStripeFeeMode(rule.stripeFeeMode),
      'planFallbackReceivesDeliveryFee': rule.restaurantReceivesDeliveryFee,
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
