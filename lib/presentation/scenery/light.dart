import 'dart:math' as math;
import 'dart:ui';

import '../../domain/services/sky.dart';

/// One colour through the day, in the order of [DayPart]: night, twilight,
/// dawn, golden hour, day, dusk.
typedef Tints = (int, int, int, int, int, int);

/// Mixes two colours the way the eye does (OKLab), so that orange into blue
/// never turns grey on the way.
Color blend(Color a, Color b, double t) {
  if (t <= 0) return a;
  if (t >= 1) return b;
  final (l1, a1, b1) = _toLab(a);
  final (l2, a2, b2) = _toLab(b);
  return _fromLab(l1 + (l2 - l1) * t, a1 + (a2 - a1) * t, b1 + (b2 - b1) * t)
      .withValues(alpha: a.a + (b.a - a.a) * t);
}

(double, double, double) _toLab(Color c) {
  double line(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double root(double v) => math.pow(v, 1 / 3).toDouble();
  final r = line(c.r), g = line(c.g), b = line(c.b);
  final l = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  );
}

Color _fromLab(double lightness, double a, double b) {
  double cube(double v) => v * v * v;
  final l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b);
  final m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b);
  final s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b);
  double gamma(double v) =>
      (v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4) - 0.055).clamp(0.0, 1.0).toDouble();
  return Color.from(
    alpha: 1,
    red: gamma(math.max(0, 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)),
    green: gamma(math.max(0, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)),
    blue: gamma(math.max(0, -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)),
  );
}

/// The colours of a scene in the light there is just now. Each is mixed once
/// and kept: the light changes by the minute, the picture many times a second.
class SceneLight {
  SceneLight(this.sky);
  final Sky sky;

  late final double day = sky.daylight;

  /// How dark it is: stars, lamps and fireflies.
  late final double night = sky.share(DayPart.night) + sky.share(DayPart.twilight) * 0.62;
  late final double _dawn = sky.share(DayPart.dawn);
  late final double _dusk = sky.share(DayPart.dusk);
  late final double _golden = sky.share(DayPart.golden);

  /// The warm hours, at either end of the day.
  double get warm => math.max(math.max(_dawn, _dusk), _golden * 0.55);

  final _mixed = <Object, Color>{};

  /// A colour given for each part of the day.
  Color tint(Tints c) => _mixed[c] ??= blend(_at(c, sky.from), _at(c, sky.to), sky.mix);

  static Color _at(Tints c, DayPart part) => Color(switch (part) {
        DayPart.night => c.$1,
        DayPart.twilight => c.$2,
        DayPart.dawn => c.$3,
        DayPart.golden => c.$4,
        DayPart.day => c.$5,
        DayPart.dusk => c.$6,
      });

  /// Land, leaves, boats: a colour at night and one at noon; the low sun
  /// warms what lies between.
  Color land(int atNight, int atNoon, {double warmth = 1}) => _mixed[(atNight, atNoon, warmth)] ??= blend(
        blend(
          blend(blend(Color(atNight), Color(atNoon), day), const Color(0xFFFFC46B), 0.12 * _golden * warmth),
          const Color(0xFFC98AA6),
          0.2 * _dawn * warmth,
        ),
        const Color(0xFF55306E),
        0.34 * _dusk * warmth,
      );
}
