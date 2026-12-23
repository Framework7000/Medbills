import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/services/sky.dart';

/// A clock time in the shop (Indian time), whatever the time zone here.
DateTime shop(int y, int m, int d, int hour, [int minute = 0]) =>
    DateTime.utc(y, m, d, hour, minute).subtract(const Duration(hours: 5, minutes: 30));

void main() {
  test('sunrise and sunset in Jabalpur are right to two minutes, all year round', () {
    // From NOAA's full solar calculator, for 23.17 N 79.94 E.
    const known = {
      (2026, 12, 23): ((6, 48), (17, 31)),
      (2026, 6, 21): ((5, 25), (18, 59)),
      (2026, 3, 21): ((6, 14), (18, 22)),
      (2026, 9, 23): ((5, 59), (18, 6)),
      (2027, 1, 14): ((6, 54), (17, 45)),
      (2027, 11, 8): ((6, 19), (17, 28)),
      (2028, 2, 29): ((6, 33), (18, 13)),
    };
    known.forEach((day, sun) {
      final (y, m, d) = day;
      // Asked at any hour of that day, the answer is that day's.
      for (final hour in [0, 7, 12, 19, 23]) {
        final sky = Sky.at(shop(y, m, d, hour, 20));
        int off(DateTime got, (int, int) want) => got.difference(shop(y, m, d, want.$1, want.$2)).inSeconds.abs();
        expect(off(sky.sunrise, sun.$1), lessThan(120), reason: 'sunrise $day, asked at $hour');
        expect(off(sky.sunset, sun.$2), lessThan(120), reason: 'sunset $day, asked at $hour');
      }
    });
  });

  test('the sun crosses the sky once a day and the moon has the night', () {
    double? before;
    for (var minute = 0; minute < 24 * 60; minute += 5) {
      final now = shop(2026, 12, 23, 0, minute);
      final sky = Sky.at(now);
      expect(sky.isUp, minute >= 6 * 60 + 50 && minute < 17 * 60 + 30 ? isTrue : anything);
      expect((sky.sunAt == null) != (sky.moonAt == null), isTrue, reason: 'one of the two, at $minute');
      if (sky.sunAt != null && before != null) expect(sky.sunAt, greaterThan(before));
      before = sky.sunAt;
      final all = DayPart.values.fold<double>(0, (sum, p) => sum + sky.share(p));
      expect(all, closeTo(1, 1e-9));
      expect(sky.daylight, inInclusiveRange(0, 1));
    }
    expect(Sky.at(shop(2026, 12, 23, 12, 10)).sunAt, closeTo(0.5, 0.01));
    expect(Sky.at(shop(2026, 12, 23, 0, 10)).moonAt, closeTo(0.5, 0.01));
  });

  test('the light changes without a jump, from night to day and back', () {
    Sky at(int hour, int minute) => Sky.at(shop(2026, 12, 23, hour, minute));
    expect(at(3, 0).share(DayPart.night), 1);
    expect(at(6, 54).share(DayPart.dawn), greaterThan(0.95));
    expect(at(6, 12).share(DayPart.twilight), greaterThan(0.95));
    expect(at(7, 34).share(DayPart.golden), greaterThan(0.95));
    expect(at(12, 0).share(DayPart.day), 1);
    expect(at(16, 46).share(DayPart.golden), greaterThan(0.95));
    expect(at(17, 25).share(DayPart.dusk), greaterThan(0.95));
    expect(at(21, 0).share(DayPart.night), 1);
    // Not even across midnight.
    var last = at(0, 0);
    for (var minute = 2; minute <= 24 * 60 + 60; minute += 2) {
      final next = at(0, minute);
      for (final part in DayPart.values) {
        expect((next.share(part) - last.share(part)).abs(), lessThan(0.09), reason: '$part at $minute');
      }
      expect((next.daylight - last.daylight).abs(), lessThan(0.04), reason: 'at $minute');
      last = next;
    }
  });

  test('what comes next, and the moon as it really is', () {
    final early = shop(2026, 12, 23, 4);
    expect(Sky.at(early).nextAfter(early).sunrise, isTrue);
    final noon = shop(2026, 12, 23, 12);
    final next = Sky.at(noon).nextAfter(noon);
    expect(next.sunrise, isFalse);
    expect(next.at.difference(shop(2026, 12, 23, 17, 31)).inMinutes.abs(), lessThan(2));
    final late = shop(2026, 12, 23, 21);
    final tomorrow = Sky.at(late).nextAfter(late);
    expect(tomorrow.sunrise, isTrue);
    expect(tomorrow.at.difference(shop(2026, 12, 24, 6, 48)).inMinutes.abs(), lessThan(3));

    // Full moon 24 December 2026, new moon 8 January 2027.
    expect(Sky.at(shop(2026, 12, 24, 7)).moonPhase, closeTo(0.5, 0.03));
    final dark = Sky.at(shop(2027, 1, 8, 2)).moonPhase;
    expect(dark < 0.03 || dark > 0.97, isTrue, reason: '$dark');
  });
}
