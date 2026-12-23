import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

CarouselModel _buildBanner({
  bool isActive = true,
  DateTime? validDateStart,
  DateTime? validDateEnd,
  List<int>? validDaysOfWeek,
  String? validTimeStart,
  String? validTimeEnd,
}) {
  return CarouselModel(
    id: 'banner_1',
    emoji: '🎉',
    title: 'Bannière test',
    subtitle: 'Sous-titre',
    tagText: 'Promo',
    chipText: '-20%',
    gradientColorsHex: const ['#1E8B3A', '#104A1F'],
    ctaText: 'Découvrir',
    isActive: isActive,
    validDateStart: validDateStart,
    validDateEnd: validDateEnd,
    validDaysOfWeek: validDaysOfWeek,
    validTimeStart: validTimeStart,
    validTimeEnd: validTimeEnd,
  );
}

void main() {
  group('CarouselModel date range scheduling', () {
    test('displays strictly from 22/06/2027 to 26/06/2027 inclusive', () {
      final banner = _buildBanner(
        validDateStart: DateTime(2027, 6, 22),
        validDateEnd: DateTime(2027, 6, 26),
      );

      expect(banner.formattedDateRangeFr(), 'Du 22/06/2027 au 26/06/2027');

      final before = DateTime(2027, 6, 21, 23, 59);
      expect(banner.isWithinDateRange(before), isFalse);
      expect(banner.isWithinSchedule(before), isFalse);
      expect(banner.scheduleStatus(before), CarouselScheduleStatus.scheduled);

      final start = DateTime(2027, 6, 22, 0, 0);
      expect(banner.isWithinDateRange(start), isTrue);
      expect(banner.isWithinSchedule(start), isTrue);
      expect(banner.scheduleStatus(start), CarouselScheduleStatus.active);

      final middle = DateTime(2027, 6, 24, 14, 0);
      expect(banner.isWithinDateRange(middle), isTrue);
      expect(banner.isWithinSchedule(middle), isTrue);
      expect(banner.scheduleStatus(middle), CarouselScheduleStatus.active);

      final end = DateTime(2027, 6, 26, 23, 59);
      expect(banner.isWithinDateRange(end), isTrue);
      expect(banner.isWithinSchedule(end), isTrue);
      expect(banner.scheduleStatus(end), CarouselScheduleStatus.active);

      final after = DateTime(2027, 6, 27, 0, 0);
      expect(banner.isWithinDateRange(after), isFalse);
      expect(banner.isWithinSchedule(after), isFalse);
      expect(banner.scheduleStatus(after), CarouselScheduleStatus.expired);
    });

    test('handles single day, start-only, end-only and permanent banners', () {
      final singleDay = _buildBanner(
        validDateStart: DateTime(2027, 6, 22),
        validDateEnd: DateTime(2027, 6, 22),
      );
      expect(singleDay.formattedDateRangeFr(), 'Le 22/06/2027');
      expect(singleDay.isWithinSchedule(DateTime(2027, 6, 21, 23, 59)), isFalse);
      expect(singleDay.isWithinSchedule(DateTime(2027, 6, 22, 12, 0)), isTrue);
      expect(singleDay.isWithinSchedule(DateTime(2027, 6, 23, 0, 0)), isFalse);

      final startOnly = _buildBanner(validDateStart: DateTime(2027, 6, 22));
      expect(startOnly.formattedDateRangeFr(), 'À partir du 22/06/2027');
      expect(startOnly.scheduleStatus(DateTime(2027, 6, 21)), CarouselScheduleStatus.scheduled);
      expect(startOnly.scheduleStatus(DateTime(2028, 1, 1)), CarouselScheduleStatus.active);

      final endOnly = _buildBanner(validDateEnd: DateTime(2027, 6, 26));
      expect(endOnly.formattedDateRangeFr(), 'Jusqu\'au 26/06/2027');
      expect(endOnly.scheduleStatus(DateTime(2026, 1, 1)), CarouselScheduleStatus.active);
      expect(endOnly.scheduleStatus(DateTime(2027, 6, 27)), CarouselScheduleStatus.expired);

      final permanent = _buildBanner();
      expect(permanent.formattedDateRangeFr(), isNull);
      expect(permanent.isWithinSchedule(DateTime(2030, 5, 1)), isTrue);
      expect(permanent.scheduleStatus(DateTime(2030, 5, 1)), CarouselScheduleStatus.active);
    });

    test('serializes and parses YYYY-MM-DD, ISO strings, Timestamp and nulls', () {
      final banner = _buildBanner(
        validDateStart: DateTime(2027, 6, 22, 18, 45),
        validDateEnd: DateTime(2027, 6, 26, 3, 10),
      );
      final json = banner.toJson();
      expect(json['validDateStart'], '2027-06-22');
      expect(json['validDateEnd'], '2027-06-26');

      final fromIsoDate = CarouselModel.fromJson(json);
      expect(fromIsoDate.validDateStart, DateTime(2027, 6, 22));
      expect(fromIsoDate.validDateEnd, DateTime(2027, 6, 26));

      final fromFullIso = CarouselModel.fromJson({
        ...json,
        'validDateStart': '2027-06-22T23:30:00.000Z',
        'validDateEnd': '2027-06-26T00:05:00.000Z',
      });
      expect(fromFullIso.validDateStart, DateTime(2027, 6, 22));
      expect(fromFullIso.validDateEnd, DateTime(2027, 6, 26));

      final fromTimestamp = CarouselModel.fromJson({
        ...json,
        'validDateStart': Timestamp.fromDate(DateTime(2027, 6, 22, 10, 0)),
        'validDateEnd': Timestamp.fromDate(DateTime(2027, 6, 26, 22, 0)),
      });
      expect(fromTimestamp.validDateStart, DateTime(2027, 6, 22));
      expect(fromTimestamp.validDateEnd, DateTime(2027, 6, 26));

      final legacy = CarouselModel.fromJson({'id': 'legacy', 'title': 'Old'});
      expect(legacy.validDateStart, isNull);
      expect(legacy.validDateEnd, isNull);
      expect(legacy.isWithinSchedule(DateTime(2027, 6, 24)), isTrue);
    });

    test('combines date range with weekday, normal/overnight time windows and isActive', () {
      // 2027-06-22 is Tuesday (2), 2027-06-24 is Thursday (4)
      final normal = _buildBanner(
        validDateStart: DateTime(2027, 6, 22),
        validDateEnd: DateTime(2027, 6, 26),
        validDaysOfWeek: const [DateTime.tuesday, DateTime.thursday],
        validTimeStart: '11:30',
        validTimeEnd: '14:00',
      );
      expect(normal.isWithinSchedule(DateTime(2027, 6, 22, 11, 29)), isFalse);
      expect(normal.isWithinSchedule(DateTime(2027, 6, 22, 12, 0)), isTrue);
      expect(normal.isWithinSchedule(DateTime(2027, 6, 23, 12, 0)), isFalse); // Wednesday
      expect(normal.isWithinSchedule(DateTime(2027, 6, 24, 14, 0)), isTrue);
      expect(normal.isWithinSchedule(DateTime(2027, 6, 24, 14, 1)), isFalse);

      final overnight = _buildBanner(
        validDateStart: DateTime(2027, 6, 22),
        validDateEnd: DateTime(2027, 6, 26),
        validTimeStart: '22:00',
        validTimeEnd: '02:00',
      );
      expect(overnight.isWithinSchedule(DateTime(2027, 6, 22, 23, 15)), isTrue);
      expect(overnight.isWithinSchedule(DateTime(2027, 6, 23, 1, 30)), isTrue);
      expect(overnight.isWithinSchedule(DateTime(2027, 6, 23, 12, 0)), isFalse);

      final inactive = _buildBanner(
        isActive: false,
        validDateStart: DateTime(2027, 6, 22),
        validDateEnd: DateTime(2027, 6, 26),
      );
      expect(inactive.isWithinSchedule(DateTime(2027, 6, 24, 12, 0)), isFalse);
      expect(inactive.scheduleStatus(DateTime(2027, 6, 24, 12, 0)), CarouselScheduleStatus.inactive);
    });

    test('showCta defaults to true, round-trips false/true, and drives shouldDisplayCta', () {
      final defaultBanner = _buildBanner();
      expect(defaultBanner.showCta, isTrue);
      expect(defaultBanner.shouldDisplayCta, isTrue);

      final hidden = CarouselModel(
        id: 'b_hidden',
        emoji: '🎉',
        title: 'Sans CTA',
        subtitle: '',
        tagText: '',
        chipText: '',
        gradientColorsHex: const ['#1E8B3A', '#104A1F'],
        ctaText: 'Découvrir',
        showCta: false,
      );
      expect(hidden.shouldDisplayCta, isFalse);

      final json = hidden.toJson();
      expect(json['showCta'], isFalse);

      final restored = CarouselModel.fromJson(json);
      expect(restored.showCta, isFalse);
      expect(restored.shouldDisplayCta, isFalse);

      final legacy = CarouselModel.fromJson({'id': 'legacy_cta', 'title': 'Old', 'ctaText': 'Voir'});
      expect(legacy.showCta, isTrue);
      expect(legacy.shouldDisplayCta, isTrue);

      final blankCta = CarouselModel.fromJson({'id': 'blank_cta', 'title': 'Vide', 'ctaText': '   ', 'showCta': true});
      expect(blankCta.shouldDisplayCta, isFalse);
    });
  });
}
