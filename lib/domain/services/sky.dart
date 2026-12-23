import 'dart:math' as math;

/// The parts of a day the scenery is painted in, each with how light it is.
enum DayPart {
  night(0),
  twilight(0.12),
  dawn(0.5),
  golden(0.84),
  day(1),
  dusk(0.36);

  const DayPart(this.daylight);
  final double daylight;
}

/// The sky over the shop at one moment: how far the sun has come, or the
/// moon, and how light it is. Worked out on the device from the clock alone
/// (no internet, no location permission).
class Sky {
  const Sky._({
    required this.sunrise,
    required this.sunset,
    required this.sunAt,
    required this.moonAt,
    required this.moonPhase,
    required this.from,
    required this.to,
    required this.mix,
  });

  /// Jabalpur, Madhya Pradesh.
  static const _latitude = 23.17, _longitude = 79.94;
  static const _india = Duration(hours: 5, minutes: 30);

  /// Of the shop's day, on this device's clock.
  final DateTime sunrise;
  final DateTime sunset;

  /// How far the sun has come: 0 as it rises, 1 as it sets; null while it is
  /// down.
  final double? sunAt;

  /// The same for the night, from sunset (0) to sunrise (1).
  final double? moonAt;

  /// 0 new moon, 0.5 full moon, towards 1 new again.
  final double moonPhase;

  /// The light goes [from] one part of the day [to] the next; [mix] (0–1)
  /// says how far.
  final DayPart from;
  final DayPart to;
  final double mix;

  bool get isUp => sunAt != null;

  /// How much of [part] there is in the light just now (all add up to 1).
  double share(DayPart part) => (from == part ? 1 - mix : 0) + (to == part ? mix : 0);

  /// 0 in the dark, 1 in full daylight.
  double get daylight => from.daylight + (to.daylight - from.daylight) * mix;

  /// What comes next: sunrise or sunset, and when.
  ({bool sunrise, DateTime at}) nextAfter(DateTime now) {
    if (now.isBefore(sunrise)) return (sunrise: true, at: sunrise);
    if (now.isBefore(sunset)) return (sunrise: false, at: sunset);
    return (sunrise: true, at: _riseAndSet(_shopDay(now) + 1).$1.toLocal());
  }

  static Sky at(DateTime now) {
    final day = _shopDay(now);
    final (rise, set) = _riseAndSet(day);
    final utc = now.toUtc();
    double hoursFrom(DateTime t) => utc.difference(t).inSeconds / 3600;
    double part(DateTime a, DateTime b) =>
        (utc.difference(a).inSeconds / b.difference(a).inSeconds).clamp(0.0, 1.0);

    double? sun, moon;
    if (utc.isBefore(rise)) {
      moon = part(_riseAndSet(day - 1).$2, rise);
    } else if (utc.isBefore(set)) {
      sun = part(rise, set);
    } else {
      moon = part(set, _riseAndSet(day + 1).$1);
    }

    // From night to day in the morning and back in the evening, by hours
    // from sunrise and from sunset.
    final r = hoursFrom(rise), s = hoursFrom(set);
    final (hour, steps) = s < -5
        ? (r, const [(-1.35, DayPart.night), (-0.6, DayPart.twilight), (0.05, DayPart.dawn), (0.75, DayPart.golden), (1.9, DayPart.day)])
        : (s, const [(-1.9, DayPart.day), (-0.75, DayPart.golden), (-0.05, DayPart.dusk), (0.6, DayPart.twilight), (1.35, DayPart.night)]);
    var from = steps.first.$2, to = from, mix = 0.0;
    for (final (i, (start, part)) in steps.indexed) {
      if (hour < start) break;
      from = to = part;
      if (i + 1 == steps.length || hour >= steps[i + 1].$1) continue;
      final t = (hour - start) / (steps[i + 1].$1 - start);
      to = steps[i + 1].$2;
      mix = t * t * (3 - 2 * t);
    }

    const month = 29.530588853;
    final age = utc.difference(DateTime.utc(2000, 1, 6, 18, 14)).inMinutes / 1440 % month;
    return Sky._(
      sunrise: rise.toLocal(),
      sunset: set.toLocal(),
      sunAt: sun,
      moonAt: moon,
      moonPhase: age / month,
      from: from,
      to: to,
      mix: mix,
    );
  }

  /// The shop's own date (Indian time), as days since 1 January 2000.
  static int _shopDay(DateTime now) =>
      now.toUtc().add(_india).difference(DateTime.utc(2000)).inDays;

  /// Sunrise and sunset (UTC) of a day: the usual sunrise equation, right to
  /// a minute or two.
  static (DateTime, DateTime) _riseAndSet(int day) {
    double rad(double degrees) => degrees * math.pi / 180;
    final noon = day - _longitude / 360;
    final anomaly = rad((357.5291 + 0.98560028 * noon) % 360);
    final centre = 1.9148 * math.sin(anomaly) + 0.02 * math.sin(2 * anomaly) + 0.0003 * math.sin(3 * anomaly);
    final along = anomaly + rad(centre + 180 + 102.9372);
    final transit = noon + 0.0053 * math.sin(anomaly) - 0.0069 * math.sin(2 * along);
    final tilt = math.asin(math.sin(along) * math.sin(rad(23.4397)));
    final half = math.acos((math.sin(rad(-0.833)) - math.sin(rad(_latitude)) * math.sin(tilt)) /
            (math.cos(rad(_latitude)) * math.cos(tilt))) /
        (2 * math.pi);
    DateTime at(double days) => DateTime.utc(2000, 1, 1, 12).add(Duration(seconds: (days * 86400).round()));
    return (at(transit - half), at(transit + half));
  }
}
