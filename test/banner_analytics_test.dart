import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

CarouselModel _makeBanner({
  required String id,
  required String title,
  CarouselPlacement placement = CarouselPlacement.home,
  CarouselActionType actionType = CarouselActionType.none,
  String? actionPayload,
  String? targetRestaurantId,
  bool isSponsored = false,
  bool isActive = true,
}) {
  return CarouselModel(
    id: id,
    emoji: '🍔',
    title: title,
    subtitle: 'Promo',
    tagText: '',
    chipText: '',
    gradientColorsHex: const ['#1E8B3A', '#104A1F'],
    ctaText: 'Voir',
    placement: placement,
    actionType: actionType,
    actionPayload: actionPayload,
    targetRestaurantId: targetRestaurantId,
    isSponsored: isSponsored,
    isActive: isActive,
  );
}

AnalyticsEvent _makeBannerEvent({
  required String id,
  required String action,
  required String bannerId,
  required DateTime timestamp,
  String? userId,
  String? sessionId,
  String? restaurantId,
  String bannerTitle = 'Banner',
  String placement = 'home',
}) {
  return AnalyticsEvent(
    id: id,
    userId: userId,
    eventType: BannerAnalyticsEventTypes.eventType,
    eventAction: action,
    timestamp: timestamp,
    eventData: {
      'bannerId': bannerId,
      'bannerTitle': bannerTitle,
      'placement': placement,
      if (sessionId != null) 'sessionId': sessionId,
      if (restaurantId != null) 'restaurantId': restaurantId,
    },
  );
}

void main() {
  group('BannerAnalyticsHelper', () {
    test('resolveBannerRestaurantId prefers targetRestaurantId then open_restaurant payload', () {
      expect(
        BannerAnalyticsHelper.resolveBannerRestaurantId(
          _makeBanner(
            id: 'b1',
            title: 'A',
            actionType: CarouselActionType.open_restaurant,
            actionPayload: 'payload-resto',
            targetRestaurantId: 'target-resto',
          ),
        ),
        'target-resto',
      );
      expect(
        BannerAnalyticsHelper.resolveBannerRestaurantId(
          _makeBanner(
            id: 'b2',
            title: 'B',
            actionType: CarouselActionType.open_restaurant,
            actionPayload: 'payload-resto',
          ),
        ),
        'payload-resto',
      );
      expect(
        BannerAnalyticsHelper.resolveBannerRestaurantId(
          _makeBanner(
            id: 'b3',
            title: 'C',
            actionType: CarouselActionType.open_url,
            actionPayload: 'https://openfood.fr',
          ),
        ),
        isNull,
      );
    });

    test('bannerConcernsRestaurant matches by id or name case-insensitively', () {
      final b = _makeBanner(
        id: 'b1',
        title: 'QG Promo',
        actionType: CarouselActionType.open_restaurant,
        actionPayload: 'QG StreetFood',
      );
      expect(
        BannerAnalyticsHelper.bannerConcernsRestaurant(
          b,
          restaurantId: 'resto-qg',
          restaurantName: 'qg streetfood',
        ),
        true,
      );
      expect(
        BannerAnalyticsHelper.bannerConcernsRestaurant(
          b,
          restaurantId: 'resto-other',
          restaurantName: 'Rémy Pizza',
        ),
        false,
      );
    });

    test('aggregate computes impressions, clicks, CTR, unique visitors and date/resto filters', () {
      final b1 = _makeBanner(
        id: 'b1',
        title: 'Carnaval QG',
        placement: CarouselPlacement.home,
        actionType: CarouselActionType.open_restaurant,
        targetRestaurantId: 'r-qg',
      );
      final b2 = _makeBanner(
        id: 'b2',
        title: 'Menu QG',
        placement: CarouselPlacement.restaurant,
        targetRestaurantId: 'r-qg',
      );
      final b3 = _makeBanner(
        id: 'b3',
        title: 'Rémy Pizza Promo',
        placement: CarouselPlacement.home,
        actionType: CarouselActionType.open_restaurant,
        actionPayload: 'r-remy',
      );

      final events = [
        _makeBannerEvent(id: 'e1', action: 'impression', bannerId: 'b1', userId: 'u1', restaurantId: 'r-qg', timestamp: DateTime(2026, 12, 20)),
        _makeBannerEvent(id: 'e2', action: 'impression', bannerId: 'b1', userId: 'u1', restaurantId: 'r-qg', timestamp: DateTime(2026, 12, 21)),
        _makeBannerEvent(id: 'e3', action: 'impression', bannerId: 'b1', sessionId: 'anon-1', restaurantId: 'r-qg', timestamp: DateTime(2026, 12, 21)),
        _makeBannerEvent(id: 'e4', action: 'click', bannerId: 'b1', userId: 'u1', restaurantId: 'r-qg', timestamp: DateTime(2026, 12, 21)),
        // Outside date window (should be excluded)
        _makeBannerEvent(id: 'e5', action: 'click', bannerId: 'b1', userId: 'u2', restaurantId: 'r-qg', timestamp: DateTime(2026, 12, 1)),
        // Other restaurant event
        _makeBannerEvent(id: 'e6', action: 'impression', bannerId: 'b3', userId: 'u3', restaurantId: 'r-remy', timestamp: DateTime(2026, 12, 21)),
        _makeBannerEvent(id: 'e7', action: 'click', bannerId: 'b3', userId: 'u3', restaurantId: 'r-remy', timestamp: DateTime(2026, 12, 21)),
      ];

      final qgSummary = BannerAnalyticsHelper.aggregate(
        banners: [b1, b2, b3],
        events: events,
        startDate: DateTime(2026, 12, 15),
        endDate: DateTime(2026, 12, 25),
        restaurantId: 'r-qg',
        restaurantName: 'QG StreetFood',
      );

      expect(qgSummary.perBanner.length, 2); // b1 and b2 (even with 0 events), NOT b3
      expect(qgSummary.perBanner.first.bannerId, 'b1');
      expect(qgSummary.perBanner.first.impressions, 3);
      expect(qgSummary.perBanner.first.clicks, 1);
      expect(qgSummary.perBanner.first.uniqueViewers, 2); // u1 + anon-1
      expect(qgSummary.perBanner.first.uniqueClickers, 1); // u1
      expect(qgSummary.totalImpressions, 3);
      expect(qgSummary.totalClicks, 1);
      expect(qgSummary.ctrPercent, closeTo(33.33, 0.05));
      expect(qgSummary.perBanner[1].bannerId, 'b2');
      expect(qgSummary.perBanner[1].impressions, 0);
      expect(qgSummary.perBanner[1].clicks, 0);

      // Global summary includes all 3 banners
      final global = BannerAnalyticsHelper.aggregate(
        banners: [b1, b2, b3],
        events: events,
      );
      expect(global.perBanner.length, 3);
      expect(global.totalImpressions, 4);
      expect(global.totalClicks, 3);
      expect(global.uniqueViewers, 3); // u1, anon-1, u3
      expect(global.uniqueClickers, 3); // u1, u2, u3
    });
  });
}
