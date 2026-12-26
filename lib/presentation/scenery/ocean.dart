import 'dart:math' as math;
import 'dart:ui';

import 'art.dart';
import 'friends.dart';
import 'light.dart';

/// The open sea: islands in the haze, a lighthouse that burns at night, a
/// small sailing boat on its way across and, now and then, a dolphin.
class OceanArt extends SceneArt {
  OceanArt(super.spec) {
    final r = math.Random(3);
    for (var i = 0; i < math.max(4, w / (120 * u)); i++) {
      // Short crests on the open water, wider nearer the shore.
      final p = r.nextDouble();
      _crests.add((r.nextDouble(), p, (9 + p * 20 + r.nextDouble() * 8) * u, r.nextDouble() * 6));
    }
  }

  static const _top = (0xFF0C1738, 0xFF1B2560, 0xFF36528F, 0xFF125C9A, 0xFF0C5796, 0xFF2B2A68);
  /// The sky where words stand: dark enough for white ones at any hour.
  static const words = (0xFF16305E, 0xFF3A3F7E, 0xFF7B64A0, 0xFF2F6EA3, 0xFF1C72AE, 0xFF8C3F74);
  static const _low = (0xFF3C6690, 0xFF8E6A9C, 0xFFFFC6A0, 0xFFFFE3B2, 0xFFB9E5F0, 0xFFFF9D66);

  final _crests = <(double, double, double, double)>[];
  double get _sea => h - horizon;

  late final _swell = Ridge(h - _sea * 0.40, 1.9 * u, 96 * u, 0.7);
  late final _front = Ridge(h - _sea * 0.17, 2.3 * u, 122 * u, 2.9);

  /// Where the lighthouse stands: near the right end of the sun's way.
  late final _lamp = Offset(lerpDouble(spec.sunLeft, spec.sunRight, 0.94)!, horizon - 33 * u);

  late final Path _islands = () {
    // Two long, low ones, each a pair of soft peaks.
    Path island(double x, double wide, double tall) => Path()
      ..moveTo(x - wide, horizon + 1)
      ..cubicTo(x - wide * 0.55, horizon - tall * 0.25, x - wide * 0.5, horizon - tall, x - wide * 0.18, horizon - tall)
      ..cubicTo(x + wide * 0.02, horizon - tall, x + wide * 0.08, horizon - tall * 0.5, x + wide * 0.28, horizon - tall * 0.56)
      ..cubicTo(x + wide * 0.55, horizon - tall * 0.62, x + wide * 0.6, horizon - tall * 0.1, x + wide, horizon + 1)
      ..close();
    final path = Path();
    final n = math.max(1, (w / (560 * u)).round());
    for (var i = 0; i < n; i++) {
      path.addPath(island((i + 0.24) * w / n, 74 * u, (19 - (i % 2) * 5) * u), Offset.zero);
      path.addPath(island((i + 0.58) * w / n, 42 * u, (10 + (i % 2) * 4) * u), Offset.zero);
    }
    return path;
  }();

  @override
  void behind(Canvas canvas, SceneLight light) {
    sky(canvas, light, _top, words, _low);
    stars(canvas, light.night);
    sunAndMoon(canvas, light);
  }

  @override
  void drift(Canvas canvas, SceneLight light, double t) {
    clouds(canvas, light, t, blend(const Color(0xFF52699A), const Color(0xFFFFFFFF), light.day));
    birds(canvas, light, t);
  }

  static Color _middle(SceneLight light) => light.land(0xFF143A60, 0xFF1C84B6);
  static Color _deep(SceneLight light) => light.land(0xFF0B2543, 0xFF0E5E92);

  @override
  void land(Canvas canvas, SceneLight light) {
    final haze = light.tint(_low);
    canvas.drawPath(_islands, Paint()..color = blend(light.land(0xFF24416C, 0xFF6FA9CF), haze, 0.32));

    final back = blend(light.land(0xFF1D4A72, 0xFF3AA3CB), haze, 0.34);
    final middle = _middle(light), deep = _deep(light);
    canvas.drawRect(
      Rect.fromLTRB(0, horizon, w, h),
      Paint()
        ..shader = Gradient.linear(Offset(0, horizon), Offset(0, h), [back, middle, deep], [0, 0.5, 1]),
    );
    _lighthouse(canvas, light);
  }

  @override
  void alive(Canvas canvas, SceneLight light, double t, Friends? friends) {
    _beam(canvas, light, t);
    _glitter(canvas, light, t);
    _lines(canvas, light, t);
    _boat(canvas, light, t);
    if (!calm) _dolphin(canvas, light, t);

    // Called, the dolphin comes up right there.
    final called = friends?.ground;
    if (called != null && called.sinceCalled(t) < _leap) {
      _dolphinAt(canvas, light, called.sinceCalled(t) / _leap, called.goal.dx - (called.right ? 23 : -23) * u, called.right);
    }

    final middle = _middle(light), deep = _deep(light);
    under(canvas, _swell, blend(middle, deep, 0.45), deep, -t * 3.2 * u);
    under(canvas, _front, blend(middle, deep, 0.85), blend(deep, const Color(0xFF041426), 0.25), t * 4.4 * u);
  }

  /// The light of the sun, or the moon, on the water below it.
  void _glitter(Canvas canvas, SceneLight light, double t) {
    final from = sunNow(light) ?? moonNow(light);
    if (from == null) return;
    final sunny = light.sky.isUp;
    final color = sunny ? blend(const Color(0xFFFFF4C8), const Color(0xFFFFD3A0), light.warm) : const Color(0xFFDDE8FF);
    final strength = (sunny ? 0.62 : 0.5 * light.night) * (calm ? 0.5 : 1);
    final paint = Paint()..strokeCap = StrokeCap.round;
    const rows = 7;
    for (var i = 0; i < rows; i++) {
      final p = (i + 0.6) / rows;
      final y = horizon + p * _sea * 0.66;
      final wide = (4 + p * 21) * u * (0.62 + 0.38 * wave(t, 4.2 + i % 3, i * 1.9));
      final x = from.dx + wave(t, 7.5, i * 2.4) * (1 + p * 5) * u;
      paint
        ..strokeWidth = (0.9 + p * 1.1) * u
        ..color = color.withValues(alpha: strength * (1 - p * 0.55));
      canvas.drawLine(Offset(x - wide / 2, y), Offset(x + wide / 2, y), paint);
    }
  }

  void _lines(Canvas canvas, SceneLight light, double t) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final color = light.land(0xFF6E9CC8, 0xFFE2F7FF);
    for (final (x0, p, wide, phase) in _crests) {
      final x = (x0 * (w + 80 * u) + t * (1 + p * 1.8) * u) % (w + 80 * u) - 40 * u;
      final y = horizon + (0.12 + p * 0.5) * _sea;
      paint
        ..strokeWidth = (0.8 + p * 0.6) * u
        ..color = color.withValues(alpha: 0.34 * (0.6 + 0.4 * wave(t, 8, phase)));
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..relativeQuadraticBezierTo(wide * 0.25, -1.7 * u, wide * 0.5, 0)
          ..relativeQuadraticBezierTo(wide * 0.25, 1.7 * u, wide * 0.5, 0),
        paint,
      );
    }
  }

  /// The beam of the lighthouse goes round slowly, and only in the dark.
  void _beam(Canvas canvas, SceneLight light, double t) {
    if (light.night <= 0.05) return;
    final reach = 120 * u * math.cos(t * 2 * math.pi / 14);
    if (reach.abs() <= 1) return;
    canvas.drawPath(
      Path()
        ..moveTo(_lamp.dx, _lamp.dy - 1.4 * u)
        ..lineTo(_lamp.dx + reach, _lamp.dy - 13 * u)
        ..lineTo(_lamp.dx + reach, _lamp.dy + 9 * u)
        ..lineTo(_lamp.dx, _lamp.dy + 1.4 * u)
        ..close(),
      Paint()
        ..shader = Gradient.linear(_lamp, _lamp + Offset(reach, 0), [
          const Color(0xFFFFE9A8).withValues(alpha: (calm ? 0.16 : 0.42) * light.night),
          const Color(0x00FFE9A8),
        ]),
    );
  }

  void _lighthouse(Canvas canvas, SceneLight light) {
    final x = _lamp.dx, foot = horizon + 3.5 * u;
    final rock = light.land(0xFF1A2C4A, 0xFF5B7590), shade = light.land(0xFF13213A, 0xFF455E7A);
    canvas.drawPath(
      Path()
        ..moveTo(x - 30 * u, foot)
        ..quadraticBezierTo(x - 22 * u, foot - 9 * u, x - 9 * u, foot - 9.5 * u)
        ..lineTo(x + 9 * u, foot - 9.5 * u)
        ..quadraticBezierTo(x + 20 * u, foot - 7 * u, x + 27 * u, foot)
        ..close(),
      Paint()..color = rock,
    );
    canvas.drawPath(
      Path()
        ..moveTo(x + 2 * u, foot - 9.5 * u)
        ..lineTo(x + 9 * u, foot - 9.5 * u)
        ..quadraticBezierTo(x + 20 * u, foot - 7 * u, x + 27 * u, foot)
        ..lineTo(x + 6 * u, foot)
        ..close(),
      Paint()..color = shade,
    );
    // The tower, lit from the left, with its red bands.
    final top = _lamp.dy + 3 * u, low = foot - 9 * u;
    double half(double y) => lerpDouble(2.5, 4.4, (y - top) / (low - top))! * u;
    Path band(double a, double b, [double from = -1]) {
      final ya = lerpDouble(top, low, a)!, yb = lerpDouble(top, low, b)!;
      return Path()
        ..moveTo(x + half(ya) * from, ya)
        ..lineTo(x + half(ya), ya)
        ..lineTo(x + half(yb), yb)
        ..lineTo(x + half(yb) * from, yb)
        ..close();
    }

    canvas.drawPath(band(0, 1), Paint()..color = light.land(0xFF7C8DB4, 0xFFFDFBF5));
    final red = Paint()..color = light.land(0xFF6B3550, 0xFFE2604F);
    canvas
      ..drawPath(band(0.16, 0.38), red)
      ..drawPath(band(0.62, 0.84), red)
      ..drawPath(band(0, 1, 0.2), Paint()..color = const Color(0xFF10213C).withValues(alpha: 0.16));
    final dark = Paint()..color = light.land(0xFF1B2540, 0xFF3A4A63);
    canvas.drawRect(Rect.fromLTRB(x - 3.7 * u, top - 0.9 * u, x + 3.7 * u, top + 0.5 * u), dark);
    canvas.drawRect(Rect.fromLTRB(x - 2 * u, top - 5 * u, x + 2 * u, top - 0.9 * u),
        Paint()..color = blend(light.land(0xFFFFE9A8, 0xFFBFDCEB, warmth: 0), const Color(0xFFFFF0BE), light.night));
    canvas.drawPath(
      Path()
        ..moveTo(x - 3 * u, top - 5 * u)
        ..quadraticBezierTo(x, top - 9.2 * u, x + 3 * u, top - 5 * u)
        ..close(),
      dark,
    );
    glow(canvas, _lamp, 15 * u, const Color(0xFFFFE6A0), (calm ? 0.3 : 0.75) * light.night);
  }

  /// How long the dolphin is out of the water.
  static const _leap = 2.6;

  /// By itself it comes now and then, by daylight.
  void _dolphin(Canvas canvas, SceneLight light, double t) {
    const every = 47.0;
    final now = (t + 4) % every;
    if (now > _leap || light.day < 0.2) return;
    final turn = ((t + 4) ~/ every) % 3;
    _dolphinAt(canvas, light, now / _leap, lerpDouble(spec.sunLeft, spec.sunRight, 0.14 + 0.27 * turn)!, true);
  }

  void _dolphinAt(Canvas canvas, SceneLight light, double p, double from, bool right) {
    final y = h - _sea * 0.34, ahead = right ? 1.0 : -1.0;
    // Up out of the swell and down again, nose first.
    final at = Offset(from + ahead * p * 46 * u, y + 7 * u - math.sin(math.pi * p) * 27 * u);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, w, y + 2 * u))
      ..translate(at.dx, at.dy)
      ..scale(ahead * u * 0.86, u * 0.86)
      ..rotate(-0.95 + 1.9 * p);
    canvas
      ..drawPath(
          Path()
            ..moveTo(15.4, 1.6)
            ..quadraticBezierTo(12.6, -1.6, 10.6, -2.4)
            ..cubicTo(5, -6.2, -4, -5.4, -11, 0.4)
            ..quadraticBezierTo(-14.6, -2.4, -17, -2)
            ..quadraticBezierTo(-15.4, 1, -13.2, 1.9)
            ..quadraticBezierTo(-15, 4, -15.4, 6.6)
            ..quadraticBezierTo(-11.8, 5.6, -10, 2.6)
            ..cubicTo(-3, 3.4, 6, 4.6, 11, 2.4)
            ..close(),
          Paint()..color = light.land(0xFF3E5678, 0xFF5B86A8))
      ..drawPath(
          Path()
            ..moveTo(1.4, -4.9)
            ..quadraticBezierTo(-2, -9.6, -5, -9.4)
            ..quadraticBezierTo(-3.4, -6, -3.6, -3.8)
            ..close(),
          Paint()..color = light.land(0xFF334868, 0xFF466F92))
      ..drawPath(
          Path()
            ..moveTo(13.6, 1.8)
            ..cubicTo(8, 3, 0, 1.4, -8, 1.9)
            ..cubicTo(-2, 3.6, 6, 4.6, 11, 2.4)
            ..close(),
          Paint()..color = light.land(0xFF6D84A4, 0xFFD6E8F2))
      ..drawCircle(const Offset(10, -0.6), 0.6, Paint()..color = const Color(0xFF14283C));
    canvas.restore();
    final drop = Paint()..color = const Color(0xFFEAF8FF);
    for (final (i, (start, x)) in [(0.10, from + ahead * 5 * u), (0.90, from + ahead * 42 * u)].indexed) {
      final q = (p - start + 0.10) / 0.34;
      if (q < 0 || q > 1) continue;
      for (final (j, dx) in const [-6.0, -2.4, 1.8, 6.4].indexed) {
        final up = math.sin(math.pi * q) * (6 + (i + j) % 3 * 2.4) * u;
        canvas.drawCircle(Offset(x + dx * u * (0.6 + q), y - up), (1.1 - 0.5 * q) * u,
            drop..color = const Color(0xFFEAF8FF).withValues(alpha: 0.85 * (1 - q)));
      }
    }
  }

  @override
  late final List<Offset> high = [
    // On the lighthouse, on its rock, and on the water.
    Offset(_lamp.dx, _lamp.dy - 5.2 * u),
    Offset(_lamp.dx - 19 * u, horizon - 3.4 * u),
    for (final (x, y) in const [(0.12, 0.22), (0.34, 0.3), (0.55, 0.2), (0.7, 0.34)])
      Offset(lerpDouble(spec.sunLeft, spec.sunRight, x)!, horizon + _sea * y),
  ];

  @override
  late final List<Offset> low = [Offset(w / 2, h - _sea * 0.34)];

  @override
  double get floor => horizon + _sea * 0.38;

  @override
  void company(Canvas canvas, SceneLight light, double t, Friends friends) {
    friends.ground.live(t, low, pace: 400 * u, stay: 1e6);
    final gull = friends.air;
    final at = gull.live(t, high, pace: 54 * u, stay: 12, bend: 0.16, below: open);
    final resting = !gull.moves(t) && high.any((p) => (p - at).distance < 1);
    final glad = gull.pleased(t);
    if (resting) {
      final afloat = at.dy > horizon;
      final bob = afloat ? wave(t, 4.7) * 0.9 * u : 0.0;
      if (afloat) {
        canvas.drawOval(Rect.fromCenter(center: at + Offset(0, bob + 0.7 * u), width: 15 * u, height: 2.4 * u),
            Paint()..color = const Color(0xFF04182C).withValues(alpha: 0.2));
      }
      stand(canvas, at + Offset(0, bob), u * 0.92, gull.right, () => _gull(canvas, light, t, afloat: afloat));
    } else {
      stand(canvas, at - Offset(0, 3 * u), u * 0.92, gull.right, () => _gliding(canvas, light, t, gull.moves(t) ? 1 : 0.5));
    }
    hearts(canvas, at - Offset(0, 9 * u), glad);
    final dolphin = friends.ground.pleased(t);
    if (dolphin != null) hearts(canvas, Offset(friends.ground.goal.dx, h - _sea * 0.34 - 22 * u), dolphin);
  }

  (Paint, Paint, Paint, Paint) _plumage(SceneLight light) => (
        Paint()..color = light.land(0xFFB9C4E2, 0xFFFFFFFF, warmth: 0.6),
        Paint()..color = light.land(0xFF7F8DB6, 0xFFC3D1DE, warmth: 0.6),
        Paint()..color = light.land(0xFF1A2344, 0xFF39465C, warmth: 0.4),
        Paint()..color = light.land(0xFFC79A5C, 0xFFFFB22E, warmth: 0.3),
      );

  /// A gull at rest, about 14 long; its feet only show on land.
  void _gull(Canvas canvas, SceneLight light, double t, {required bool afloat}) {
    final (white, grey, dark, yellow) = _plumage(light);
    final low = afloat ? 1.6 : -2.2;
    if (!afloat) {
      final leg = Paint()
        ..strokeWidth = 0.7
        ..color = yellow.color;
      canvas
        ..drawLine(const Offset(-0.8, -2.4), const Offset(-0.8, 0), leg)
        ..drawLine(const Offset(0.9, -2.4), const Offset(0.9, 0), leg);
    }
    canvas
      ..save()
      ..translate(0, low)
      ..drawPath(
          Path()
            ..moveTo(-7.4, -4.6)
            ..quadraticBezierTo(-3.4, -4.4, -0.6, -4.8)
            ..cubicTo(2.2, -5.4, 2.6, -8.6, 5, -8.6)
            ..cubicTo(7.4, -8.6, 7.4, -5.4, 6.4, -3.6)
            ..cubicTo(5.2, -0.6, 1.8, 0.2, -1.2, 0)
            ..cubicTo(-4.4, -0.2, -6.2, -2, -7.4, -4.6)
            ..close(),
          white)
      ..drawPath(
          Path()
            ..moveTo(-8.8, -4.9)
            ..quadraticBezierTo(-3, -5.8, 1.6, -4.4)
            ..quadraticBezierTo(1.4, -1.4, -2, -1.5)
            ..quadraticBezierTo(-5.6, -1.9, -8.8, -4.9)
            ..close(),
          grey)
      ..drawPath(
          Path()
            ..moveTo(-8.8, -4.9)
            ..lineTo(-5.6, -5.3)
            ..lineTo(-5.4, -2.8)
            ..close(),
          dark)
      ..drawPath(
          Path()
            ..moveTo(6.7, -7.5)
            ..lineTo(9.9, -6.3)
            ..lineTo(6.6, -5.7)
            ..close(),
          yellow)
      ..drawCircle(const Offset(5.5, -7.2), 0.55, Paint()..color = const Color(0xFF18223A))
      ..restore();
  }

  void _gliding(Canvas canvas, SceneLight light, double t, double hurry) {
    final (white, grey, dark, yellow) = _plumage(light);
    // A few beats, then a glide.
    final rest = 0.5 + 0.5 * wave(t, 4.4);
    final beat = lerpDouble(0.45, math.sin(t * 2 * math.pi * 1.5), hurry * rest)!;
    void wing(double lift, double back, Paint paint) {
      final tip = Offset(-4.6 - back, -10.8 * lift);
      canvas
        ..drawPath(
            Path()
              ..moveTo(3, -1.2)
              ..quadraticBezierTo(2 - back, -7.6 * lift - 0.8, tip.dx, tip.dy)
              ..quadraticBezierTo(-4.2 - back, -4 * lift, -2.6, -0.6)
              ..close(),
            paint)
        ..drawPath(
            Path()
              ..moveTo(tip.dx, tip.dy)
              ..lineTo(tip.dx + 2.9, tip.dy + 2.0 * lift.sign * lift.abs() + 0.2)
              ..lineTo(tip.dx + 0.4, tip.dy + 3.8 * lift)
              ..close(),
            dark);
    }

    wing(beat * 0.86 + 0.16, 1.6, grey);
    canvas
      ..drawPath(
          Path()
            ..moveTo(7.4, -2.2)
            ..cubicTo(6.6, -4.4, 3.6, -3.4, 1, -2.4)
            ..cubicTo(-2, -2, -5.4, -1.8, -8.6, -1.6)
            ..quadraticBezierTo(-6.4, 0.2, -4.6, 0.9)
            ..cubicTo(-1, 2.2, 5, 1.8, 7.4, -2.2)
            ..close(),
          white)
      ..drawPath(
          Path()
            ..moveTo(7, -2.9)
            ..lineTo(10, -1.7)
            ..lineTo(6.9, -1.2)
            ..close(),
          yellow)
      ..drawCircle(const Offset(5.6, -2.5), 0.5, Paint()..color = const Color(0xFF18223A));
    wing(beat, 0, grey);
  }

  void _boat(Canvas canvas, SceneLight light, double t) {
    final span = w + 90 * u;
    final x = (lerpDouble(spec.sunLeft, spec.sunRight, 0.3)! + 45 * u + t * 1.7 * u) % span - 45 * u;
    final y = horizon + _sea * 0.42 + wave(t, 5.6) * 1.1 * u;
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(wave(t, 7.4, 1) * 0.032)
      ..scale(u * 0.98);
    final sail = light.land(0xFF8796C2, 0xFFFFFDF6), fold = light.land(0xFF6C7AAA, 0xFFE3E8F2);
    final hull = light.land(0xFF4A2C44, 0xFFD96C4C), rim = light.land(0xFF6B4458, 0xFFF3A27E);
    canvas
      // Its reflection.
      ..drawOval(const Rect.fromLTRB(-15, 4, 15, 8.5), Paint()..color = const Color(0xFF04182C).withValues(alpha: 0.2))
      ..drawRect(const Rect.fromLTRB(-0.55, -30, 0.55, 0), Paint()..color = light.land(0xFF2B2740, 0xFF7A5544))
      ..drawPath(
          Path()
            ..moveTo(1.6, -28.5)
            ..quadraticBezierTo(11.5, -15, 14, -3.4)
            ..quadraticBezierTo(7, -1.6, 1.6, -2.4)
            ..close(),
          Paint()..color = sail)
      ..drawPath(
          Path()
            ..moveTo(-1.6, -25)
            ..quadraticBezierTo(-8.5, -14, -12, -3)
            ..quadraticBezierTo(-6, -1.8, -1.6, -2.6)
            ..close(),
          Paint()..color = fold)
      ..drawPath(
          Path()
            ..moveTo(-15.5, -1)
            ..quadraticBezierTo(0, 2.2, 16.5, -2)
            ..quadraticBezierTo(13, 6, 8.5, 6.6)
            ..lineTo(-9, 6.6)
            ..quadraticBezierTo(-13.6, 5, -15.5, -1)
            ..close(),
          Paint()..color = hull)
      ..drawPath(
          Path()
            ..moveTo(-15.5, -1)
            ..quadraticBezierTo(0, 2.2, 16.5, -2)
            ..lineTo(15.4, 0.6)
            ..quadraticBezierTo(0, 4.4, -14.8, 1.2)
            ..close(),
          Paint()..color = rim);
    if (light.night > 0.05) {
      glow(canvas, const Offset(15, -4.5), 9, const Color(0xFFFFD98A), 0.7 * light.night);
      canvas.drawCircle(const Offset(15, -4.5), 1.3, Paint()..color = const Color(0xFFFFF0C2).withValues(alpha: light.night));
    }
    canvas.restore();
  }
}
