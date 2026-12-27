import 'dart:math' as math;
import 'dart:ui';

import 'art.dart';
import 'friends.dart';
import 'light.dart';

/// Christmas in a small village: snow falls, smoke rises from the chimneys
/// and the lights on the tree take their time. Santa's sleigh is about, and a
/// penguin with a hat of its own.
class ChristmasArt extends SceneArt {
  ChristmasArt(super.spec) {
    final r = math.Random(24);
    // Mountains, shoulder to shoulder.
    // Behind the words of a phone's title they stay low: snow is as white.
    for (var x = -20 * u; x < w + 40 * u; x += (34 + r.nextDouble() * 34) * u) {
      final tall = (26 + r.nextDouble() * 22) * u * (calm ? 0.5 : 1), half = tall * (0.95 + r.nextDouble() * 0.35);
      _mountain(x, tall, half, (r.nextDouble() - 0.5) * 0.3);
    }
    // The wood behind the houses.
    for (var x = -8 * u; x < w + 10 * u; x += (7 + r.nextDouble() * 9) * u) {
      _pine(_far, null, _farSnow, x, _back.at(x) + 2 * u, (13 + r.nextDouble() * 12) * u);
    }
    // Houses along the whole width; the tree has its own place among them.
    var kind = 0;
    for (final x in _homes(r)) {
      _houses.add((x, kind == 1 ? 1 : 0, kind++ % 3, 0.9 + r.nextDouble() * 0.22));
    }
    // Nearer pines, but never before a door, nor before the tree.
    for (var x = -4 * u; x < w + 12 * u; x += (15 + r.nextDouble() * 34) * u) {
      final clear = _houses.every((house) => (house.$1 - x).abs() > 17 * u) && (x - _treeAt.dx).abs() > 27 * u && (x - _snowman.dx).abs() > 15 * u;
      if (clear) _pine(_near, _nearShade, _nearSnow, x, _front.at(x) + (1 + r.nextDouble() * 4) * u, (25 + r.nextDouble() * 15) * u);
    }
    for (var i = 0; i < math.max(8, w / (26 * u)); i++) {
      _glints.add((Offset(r.nextDouble() * w, lerpDouble(horizon + 20 * u, h - 3 * u, r.nextDouble())!), r.nextDouble() * 6));
    }
    final flakes = (w * h / (calm ? 2600 : 5200)).round().clamp(18, 190);
    for (var i = 0; i < flakes; i++) {
      _flakes.add((r.nextDouble(), r.nextDouble(), r.nextDouble(), r.nextDouble() * 6));
    }
  }

  static const _top = (0xFF0A1433, 0xFF192457, 0xFF3A4C86, 0xFF1D5691, 0xFF195A98, 0xFF292A63);

  /// The sky where words stand: dark enough for white ones at any hour.
  static const words = (0xFF15264D, 0xFF2D3A76, 0xFF5E5189, 0xFF2F6295, 0xFF286CA6, 0xFF7A4379);
  static const _low = (0xFF43609A, 0xFF8D71AC, 0xFFFFCFBE, 0xFFFFE4C6, 0xFFDCEDF8, 0xFFFFA68C);

  /// The four colours of the lights.
  static const lamps = [Color(0xFFFF5A4F), Color(0xFFFFD45E), Color(0xFF58D68A), Color(0xFF6CB8FF)];

  late final _back = Ridge(horizon + 5 * u, 2.6 * u, 230 * u, 0.6);
  late final _front = Ridge(horizon + 17 * u, 3 * u, 300 * u, 2.4);
  late final _drift = Ridge(horizon + 33 * u, 3 * u, 210 * u, 4.4);

  double _x(double along) => lerpDouble(spec.sunLeft, spec.sunRight, along)!;

  late final _treeAt = Offset(_x(0.66), math.min(horizon + 25 * u, h - 7 * u));
  late final double _treeTall = 63 * u;
  late final _snowman = Offset(_x(0.66) - 36 * u, math.min(horizon + 29 * u, h - 4 * u));

  final _peaks = Path(), _peakShade = Path(), _caps = Path();
  final _far = Path(), _farSnow = Path(), _near = Path(), _nearShade = Path(), _nearSnow = Path();
  final _houses = <(double, int, int, double)>[];
  final _glints = <(Offset, double)>[];
  final _flakes = <(double, double, double, double)>[];

  List<double> _homes(math.Random r) {
    final out = <double>[];
    for (var x = _x(0.04); x > -20 * u; x -= (58 + r.nextDouble() * 40) * u) {
      out.insert(0, x);
    }
    for (var x = _x(0.04) + (40 + r.nextDouble() * 10) * u; x < w + 20 * u; x += (44 + r.nextDouble() * 42) * u) {
      // Room for the tree, its presents and the snowman.
      if (x > _treeAt.dx - 49 * u && x < _treeAt.dx + 30 * u) x = _treeAt.dx + 37 * u;
      out.add(x);
    }
    return out;
  }

  void _mountain(double x, double tall, double half, double lean) {
    final top = Offset(x + lean * half, horizon + 6 * u - tall), foot = horizon + 8 * u;
    _peaks
      ..moveTo(x - half, foot)
      ..lineTo(top.dx, top.dy)
      ..lineTo(x + half, foot)
      ..close();
    _peakShade
      ..moveTo(top.dx, top.dy)
      ..lineTo(x + half, foot)
      ..lineTo(x + half * 0.12, foot)
      ..lineTo(top.dx + half * 0.16, top.dy + tall * 0.5)
      ..lineTo(top.dx - half * 0.02, top.dy + tall * 0.3)
      ..close();
    Offset side(double to, double p) => Offset.lerp(top, Offset(to, foot), p)!;
    final l = side(x - half, 0.4), rr = side(x + half, 0.36);
    _caps
      ..moveTo(top.dx, top.dy)
      ..lineTo(rr.dx, rr.dy)
      ..lineTo(lerpDouble(l.dx, rr.dx, 0.72)!, rr.dy - tall * 0.06)
      ..lineTo(lerpDouble(l.dx, rr.dx, 0.55)!, rr.dy + tall * 0.07)
      ..lineTo(lerpDouble(l.dx, rr.dx, 0.36)!, l.dy - tall * 0.07)
      ..lineTo(lerpDouble(l.dx, rr.dx, 0.2)!, l.dy + tall * 0.05)
      ..lineTo(l.dx, l.dy)
      ..close();
  }

  static const _tiers = [(0.0, 0.42, 0.165), (0.21, 0.70, 0.245), (0.45, 0.97, 0.32)];

  /// A pine with snow lying on its branches.
  static void _pine(Path body, Path? shade, Path snow, double x, double foot, double tall) {
    for (final (a, b, half) in _tiers) {
      final top = foot - tall * (1 - a), low = foot - tall * (1 - b), wide = tall * half;
      final mid = top + (low - top) * 0.62, droop = tall * 0.03;
      body
        ..moveTo(x, top)
        ..quadraticBezierTo(x + wide * 0.28, mid, x + wide, low)
        ..quadraticBezierTo(x + wide * 0.5, low + droop, x, low + droop * 0.6)
        ..quadraticBezierTo(x - wide * 0.5, low + droop, x - wide, low)
        ..quadraticBezierTo(x - wide * 0.28, mid, x, top)
        ..close();
      shade
        ?..moveTo(x, top)
        ..quadraticBezierTo(x + wide * 0.28, mid, x + wide, low)
        ..quadraticBezierTo(x + wide * 0.5, low + droop, x + wide * 0.16, low + droop * 0.6)
        ..quadraticBezierTo(x + wide * 0.02, mid, x, top)
        ..close();
      final edge = top + (low - top) * 0.66, reach = wide * 0.5;
      snow
        ..moveTo(x, top - tall * 0.006)
        ..quadraticBezierTo(x + wide * 0.2, top + (low - top) * 0.46, x + reach, edge)
        ..quadraticBezierTo(x + reach * 0.66, edge + tall * 0.035, x + reach * 0.36, edge - tall * 0.02)
        ..quadraticBezierTo(x + reach * 0.08, edge + tall * 0.05, x - reach * 0.26, edge - tall * 0.015)
        ..quadraticBezierTo(x - reach * 0.6, edge + tall * 0.04, x - reach, edge)
        ..quadraticBezierTo(x - wide * 0.2, top + (low - top) * 0.46, x, top - tall * 0.006)
        ..close();
    }
  }

  @override
  void behind(Canvas canvas, SceneLight light) {
    sky(canvas, light, _top, words, _low);
    stars(canvas, light.night);
  }

  /// A faint northern light, on dark nights: two curtains that sway and
  /// breathe, the one while the other rests.
  @override
  List<Veil> veils(SceneLight light) => [
        if (!calm && light.night >= 0.3 && h - horizon >= 24 * u)
          for (final part in const [0, 1])
            Veil(
              'aurora$part',
              Rect.fromLTRB(-14 * u, up(0.12) - sunk(0.12) - 68 * u, w + 14 * u, up(0.3) - sunk(0.3) + 68 * u),
              (canvas) => _aurora(canvas, light, part),
              (t) {
                final sway = wave(t, 37 + part * 9, part * 2.6);
                return (sway * 9 * u, sway * 5 * u + sunk(0.2), 0.72 + 0.28 * wave(t, 17 + part * 4, part * 2.9));
              },
            ),
      ];

  @override
  void drift(Canvas canvas, SceneLight light, double t) =>
      clouds(canvas, light, t, blend(const Color(0xFF5A6C9C), const Color(0xFFFFFFFF), light.day), strength: 0.3);

  @override
  void land(Canvas canvas, SceneLight light) {
    final haze = light.tint(_low);
    final rock = blend(light.land(0xFF31467A, 0xFF7FA6CC), haze, 0.4);
    canvas
      ..drawPath(_peaks, Paint()..color = rock)
      ..drawPath(_peakShade, Paint()..color = blend(rock, light.land(0xFF22345F, 0xFF5E88B6), 0.45))
      ..drawPath(_caps, Paint()..color = blend(light.land(0xFF8DA2D2, 0xFFFFFFFF), haze, 0.22));

    final snow = light.land(0xFF7F96C6, 0xFFFFFFFF, warmth: 1.3);
    final wood = blend(light.land(0xFF243F63, 0xFF5B9A94), haze, 0.3);
    canvas
      ..drawPath(_far, Paint()..color = wood)
      ..drawPath(_farSnow, Paint()..color = blend(snow, haze, 0.25).withValues(alpha: 0.85));
    under(canvas, _back, light.land(0xFF6C84B8, 0xFFF1F7FC, warmth: 1.3), light.land(0xFF4D659C, 0xFFD5E5F3, warmth: 1.3));
    for (final (x, church, kind, size) in _houses) {
      church == 1 ? _church(canvas, light, x, size) : _cottage(canvas, light, x, kind, size);
    }
    under(canvas, _front, light.land(0xFF7A92C4, 0xFFFFFFFF, warmth: 1.3), light.land(0xFF4A6096, 0xFFCFE1F1, warmth: 1.3));
    canvas
      ..drawPath(_near, Paint()..color = light.land(0xFF173F4B, 0xFF2C8360))
      ..drawPath(_nearShade, Paint()..color = light.land(0xFF102F3E, 0xFF1D674E))
      ..drawPath(_nearSnow, Paint()..color = snow);
    if (h - horizon > 24 * u) {
      under(canvas, _drift, light.land(0xFF7189BC, 0xFFF3F8FD, warmth: 1.3).withValues(alpha: 0.55),
          light.land(0xFF455B90, 0xFFC5DAED, warmth: 1.3).withValues(alpha: 0.8));
    }
    _tree(canvas, light);
  }

  @override
  void alive(Canvas canvas, SceneLight light, double t, Friends? friends) {
    _smoke(canvas, light, t);
    _twinkle(canvas, light, t);
    if (h - horizon > 24 * u) {
      _snowperson(canvas, light, t, friends?.look);
      _glitter(canvas, light, t);
    }
    if (friends == null) _snowfall(canvas, light, t);
  }

  /// Every second light of it.
  void _aurora(Canvas canvas, SceneLight light, int part) {
    final n = math.max(4, (w / (86 * u)).round());
    for (final (row, (y, color, a)) in const [(0.12, Color(0xFF45E0A0), 0.17), (0.3, Color(0xFF5B9BF5), 0.13)].indexed) {
      for (var i = (part + row) % 2; i <= n; i += 2) {
        canvas
          ..save()
          ..translate((i + 0.3 * row) * w / n, up(y) - sunk(y) + math.sin(i * 1.25 + row * 2.2) * 17 * u)
          ..rotate(-0.34 + 0.16 * math.sin(i * 1.7))
          ..scale(1.25, 0.36);
        glow(canvas, Offset.zero, 74 * u, color, a * light.night);
        canvas.restore();
      }
    }
  }

  // ── The village ─────────────────────────────────────────────────────────

  Color _lamplight(SceneLight light) =>
      blend(light.land(0xFFFFD98A, 0xFFFFE3A6, warmth: 0), const Color(0xFFFFDD8C), light.night);

  void _cottage(Canvas canvas, SceneLight light, double x, int kind, double size) {
    final foot = _back.at(x) + 5 * u;
    final wall = switch (kind) {
      0 => light.land(0xFF6B4059, 0xFFC9654B),
      1 => light.land(0xFF7F7093, 0xFFEFD7B0),
      _ => light.land(0xFF4E5A86, 0xFF8FB0C9),
    };
    final snow = light.land(0xFF93A8D4, 0xFFFFFFFF, warmth: 1.3), shade = light.land(0xFF6E84B6, 0xFFD6E5F2, warmth: 1.3);
    final wood = light.land(0xFF33284A, 0xFF7A4B3A);
    canvas
      ..save()
      ..translate(x, foot)
      ..scale(u * size)
      ..drawRect(const Rect.fromLTRB(5, -19.4, 8.2, -11), Paint()..color = blend(wall, const Color(0xFF402030), 0.25))
      ..drawRRect(RRect.fromLTRBR(4.5, -20.6, 8.7, -18.9, const Radius.circular(0.8)), Paint()..color = snow)
      ..drawRect(const Rect.fromLTRB(-9.4, -10.4, 9.4, 0), Paint()..color = wall)
      ..drawRect(const Rect.fromLTRB(-9.4, -10.4, 9.4, -8.9), Paint()..color = const Color(0xFF241A3A).withValues(alpha: 0.16))
      // Snow on the roof, hanging over a little.
      ..drawPath(
          Path()
            ..moveTo(0, -20)
            ..lineTo(12, -9.8)
            ..quadraticBezierTo(10.6, -7.8, 8.6, -9.2)
            ..quadraticBezierTo(6.2, -7.4, 3.8, -9.2)
            ..quadraticBezierTo(1.4, -7.2, -1.2, -9.2)
            ..quadraticBezierTo(-3.8, -7.4, -6.2, -9.2)
            ..quadraticBezierTo(-9, -7.4, -12, -9.8)
            ..close(),
          Paint()..color = snow)
      ..drawPath(
          Path()
            ..moveTo(0, -20)
            ..lineTo(12, -9.8)
            ..quadraticBezierTo(10.6, -7.8, 8.6, -9.2)
            ..quadraticBezierTo(6.8, -8, 5, -8.8)
            ..close(),
          Paint()..color = shade)
      ..drawRRect(RRect.fromLTRBAndCorners(-1.9, -6.6, 1.9, 0, topLeft: const Radius.circular(1.9), topRight: const Radius.circular(1.9)),
          Paint()..color = wood)
      ..drawCircle(const Offset(0, -4.9), 0.95, Paint()..color = light.land(0xFF3E7A5C, 0xFF3FA66B, warmth: 0.4))
      ..drawCircle(const Offset(0, -4.1), 0.36, Paint()..color = light.land(0xFFC0505C, 0xFFE8483F, warmth: 0.3));
    final lamp = Paint()..color = _lamplight(light), cross = Paint()
      ..strokeWidth = 0.42
      ..color = wood;
    for (final wx in const [-5.6, 5.6]) {
      glow(canvas, Offset(wx, -4.8), 8, const Color(0xFFFFCF78), 0.7 * light.night);
      canvas
        ..drawRRect(RRect.fromLTRBR(wx - 1.8, -6.8, wx + 1.8, -2.9, const Radius.circular(0.4)), lamp)
        ..drawLine(Offset(wx, -6.8), Offset(wx, -2.9), cross)
        ..drawLine(Offset(wx - 1.8, -4.9), Offset(wx + 1.8, -4.9), cross)
        ..drawRRect(RRect.fromLTRBR(wx - 2.3, -3, wx + 2.3, -2.2, const Radius.circular(0.4)), Paint()..color = snow);
    }
    canvas.restore();
  }

  /// Smoke from the chimneys, on its way.
  void _smoke(Canvas canvas, SceneLight light, double t) {
    if (calm) return;
    final color = light.land(0xFF8E9BC4, 0xFFFFFFFF), paint = Paint();
    for (final (x, church, kind, size) in _houses) {
      if (church == 1) continue;
      final foot = _back.at(x) + 5 * u, k = u * size;
      for (var i = 0; i < 4; i++) {
        final p = (t / 13 + i / 4 + kind * 0.13) % 1.0;
        canvas.drawCircle(
            Offset(x + (6.6 + p * 9 + math.sin(p * 5 + kind) * 1.4) * k, foot - (20.5 + p * 17) * k),
            (1.1 + p * 2.9) * k,
            paint..color = color.withValues(alpha: 0.4 * math.sin(math.pi * p)));
      }
    }
  }

  void _church(Canvas canvas, SceneLight light, double x, double size) {
    final foot = _back.at(x) + 5 * u;
    final wall = light.land(0xFF8089B4, 0xFFF6EBDC), side = light.land(0xFF656FA0, 0xFFDFD0C2);
    final snow = light.land(0xFF9DB1DA, 0xFFFFFFFF, warmth: 1.3), slate = light.land(0xFF3E4C80, 0xFF6E93B4);
    canvas
      ..save()
      ..translate(x, foot)
      ..scale(u * size)
      ..drawRect(const Rect.fromLTRB(-2, -10.5, 13, 0), Paint()..color = side)
      ..drawPath(
          Path()
            ..moveTo(-3, -10)
            ..lineTo(0, -16.6)
            ..lineTo(11.4, -16.6)
            ..lineTo(14.6, -10)
            ..quadraticBezierTo(12.4, -8.6, 10, -10)
            ..quadraticBezierTo(7, -8.4, 4, -10)
            ..quadraticBezierTo(1, -8.6, -3, -10)
            ..close(),
          Paint()..color = snow)
      ..drawRect(const Rect.fromLTRB(-8, -20, -0.4, 0), Paint()..color = wall)
      ..drawPath(
          Path()
            ..moveTo(-9, -19.6)
            ..lineTo(-4.2, -33)
            ..lineTo(0.6, -19.6)
            ..close(),
          Paint()..color = slate)
      ..drawPath(
          Path()
            ..moveTo(-4.2, -33.4)
            ..lineTo(-1.6, -26)
            ..quadraticBezierTo(-3, -24.6, -4, -26)
            ..quadraticBezierTo(-5.4, -24.2, -6.9, -25.8)
            ..close(),
          Paint()..color = snow)
      ..drawRRect(RRect.fromLTRBR(-9.4, -20.4, 1, -19, const Radius.circular(0.7)), Paint()..color = snow);
    final gold = Paint()
      ..strokeWidth = 0.75
      ..strokeCap = StrokeCap.round
      ..color = light.land(0xFFD9B36C, 0xFFE9B64A, warmth: 0.3);
    canvas
      ..drawLine(const Offset(-4.2, -33.2), const Offset(-4.2, -37), gold)
      ..drawLine(const Offset(-5.4, -35.6), const Offset(-3, -35.6), gold);
    final lamp = Paint()..color = _lamplight(light);
    void window(double cx, double top, double low, double half) {
      glow(canvas, Offset(cx, (top + low) / 2), half * 4.6, const Color(0xFFFFCF78), 0.65 * light.night);
      canvas.drawRRect(
          RRect.fromLTRBAndCorners(cx - half, top, cx + half, low, topLeft: Radius.circular(half), topRight: Radius.circular(half)), lamp);
    }

    window(-4.2, -16.6, -12.6, 1.35);
    for (final cx in const [3.0, 6.6, 10.2]) {
      window(cx, -7.4, -3.2, 0.95);
    }
    canvas
      ..drawRRect(
          RRect.fromLTRBAndCorners(-6, -6.4, -2.4, 0, topLeft: const Radius.circular(1.8), topRight: const Radius.circular(1.8)),
          Paint()..color = light.land(0xFF3A2C48, 0xFF8A4A36))
      ..restore();
  }

  // ── The tree ────────────────────────────────────────────────────────────

  void _tree(Canvas canvas, SceneLight light) {
    final k = _treeTall / 56, foot = _treeAt.dy;
    canvas
      ..save()
      ..translate(_treeAt.dx, foot)
      ..scale(k);
    canvas.drawOval(const Rect.fromLTRB(-19, -2.4, 19, 2.8), Paint()..color = const Color(0xFF16284F).withValues(alpha: 0.16));
    // All its lamps together light the snow around it.
    glow(canvas, const Offset(0, -20), 46, const Color(0xFFFFC46A), (calm ? 0.25 : 0.42) * light.night);
    canvas.drawRect(const Rect.fromLTRB(-2.4, -7, 2.4, 0), Paint()..color = light.land(0xFF3A2C40, 0xFF7B4F39));
    final green = Paint()..color = light.land(0xFF16503F, 0xFF1F8554), dark = Paint()..color = light.land(0xFF0F3C34, 0xFF156742);
    final snow = Paint()..color = light.land(0xFFA9BBE2, 0xFFFFFFFF, warmth: 1.2);
    // Bottom tier first, so that each lies over the one below.
    const tiers = [(-22.0, -4.0, 19.0), (-33.0, -16.0, 15.4), (-43.0, -28.0, 11.4), (-52.0, -39.0, 7.4)];
    for (final (top, low, wide) in tiers) {
      canvas
        ..drawPath(
            Path()
              ..moveTo(0, top)
              ..quadraticBezierTo(wide * 0.36, low - (low - top) * 0.34, wide, low)
              ..quadraticBezierTo(wide * 0.72, low + 2.2, wide * 0.44, low + 0.7)
              ..quadraticBezierTo(wide * 0.2, low + 2.6, 0, low + 0.8)
              ..quadraticBezierTo(-wide * 0.2, low + 2.6, -wide * 0.44, low + 0.7)
              ..quadraticBezierTo(-wide * 0.72, low + 2.2, -wide, low)
              ..quadraticBezierTo(-wide * 0.36, low - (low - top) * 0.34, 0, top)
              ..close(),
            green)
        ..drawPath(
            Path()
              ..moveTo(0, top)
              ..quadraticBezierTo(wide * 0.36, low - (low - top) * 0.34, wide, low)
              ..quadraticBezierTo(wide * 0.72, low + 2.2, wide * 0.44, low + 0.7)
              ..quadraticBezierTo(wide * 0.3, low + 2.2, wide * 0.18, low + 1.4)
              ..quadraticBezierTo(wide * 0.1, low - (low - top) * 0.4, 0, top)
              ..close(),
            dark);
      // A little snow at the tips.
      for (final s in const [-1.0, 1.0]) {
        canvas.drawPath(
          Path()
            ..moveTo(s * wide * 1.01, low + 0.1)
            ..quadraticBezierTo(s * wide * 0.72, low - 2.3, s * wide * 0.5, low - (low - top) * 0.2 - 0.6)
            ..quadraticBezierTo(s * wide * 0.6, low - 0.5, s * wide * 0.66, low - 0.2)
            ..quadraticBezierTo(s * wide * 0.82, low + 0.9, s * wide * 1.01, low + 0.1)
            ..close(),
          snow,
        );
      }
    }
    // Strings of lights round it, and between them the baubles.
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.42
      ..color = light.land(0xFFB89A5E, 0xFFF0CE7E, warmth: 0.2).withValues(alpha: 0.75);
    for (final (y, half, sag, _) in _strings) {
      canvas.drawPath(Path()..moveTo(-half, y)..quadraticBezierTo(0, y + sag * 2, half, y), wire);
    }
    for (final (i, at) in _bulbs.indexed) {
      lamp(canvas, at, 1.05, i, light.night);
    }
    for (final (i, (x, y, r)) in const [(-3.4, -34.6, 1.45), (4.6, -25.4, 1.6), (-7.6, -24.2, 1.5), (0.4, -13.2, 1.75), (9.6, -12.4, 1.55), (-11.0, -11.6, 1.6)].indexed) {
      final c = Offset(x, y);
      canvas
        ..drawCircle(c, r, Paint()..color = i.isEven ? light.land(0xFFB03A4C, 0xFFE8413C, warmth: 0.3) : light.land(0xFFC99A52, 0xFFFFC94F, warmth: 0.3))
        ..drawCircle(c + Offset(-r * 0.34, -r * 0.36), r * 0.3, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.75));
    }
    // The star on top.
    glow(canvas, const Offset(0, -54), 15, const Color(0xFFFFE28A), 0.32 + 0.4 * light.night);
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, d = i.isEven ? 4.3 : 1.85;
      final p = Offset(math.cos(a) * d, -54 + math.sin(a) * d);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFFFD75E));
    canvas.drawCircle(const Offset(-0.7, -54.8), 0.9, Paint()..color = const Color(0xFFFFF6CF));
    // Presents in the snow below.
    _gift(canvas, light, const Offset(-13.4, 1.6), 6.4, 5.2, 0);
    _gift(canvas, light, const Offset(-7.4, 2.6), 5.0, 3.8, 1);
    _gift(canvas, light, const Offset(9.8, 2.0), 6.8, 4.4, 2);
    _gift(canvas, light, const Offset(15.2, 1.2), 4.4, 5.6, 0);
    canvas.restore();
  }

  /// The strings of lights on the tree: how high, how wide, how much they
  /// hang, how many lamps.
  static const _strings = [(-41.5, 5.2, 2.2, 3), (-31.5, 8.6, 3.0, 5), (-20.5, 12.2, 3.6, 6), (-8.6, 15.4, 4.2, 8)];

  /// Their lamps, seen from the foot of the tree.
  static final _bulbs = [
    for (final (y, half, sag, n) in _strings)
      for (var i = 0; i < n; i++)
        Offset(lerpDouble(-half, half, (i + 0.5) / n)!, y + math.sin(math.pi * (i + 0.5) / n) * sag + 0.7),
  ];

  /// How brightly lamp [i] burns: each takes some seconds to come and go.
  static double shine(int i, double t) => 0.62 + 0.38 * math.sin(t * 2 * math.pi / (3.4 + i % 3 * 0.7) + i * 1.9);

  /// Those on the tree that burn brighter just now.
  void _twinkle(Canvas canvas, SceneLight light, double t) {
    final k = _treeTall / 56, paint = Paint();
    for (final (i, at) in _bulbs.indexed) {
      final more = shine(i, t) - 0.7;
      if (more <= 0) continue;
      canvas.drawCircle(_treeAt + at * k, 2.3 * k, paint..color = lamps[i % lamps.length].withValues(alpha: more * (1 + light.night)));
    }
    // The star on top beats slowly.
    glow(canvas, _treeAt + const Offset(0, -54) * k, 17 * k, const Color(0xFFFFE28A),
        (0.12 + 0.16 * light.night) * (0.5 + 0.5 * wave(t, 5.2)));
  }

  /// One small coloured lamp, burning as brightly as [on] says.
  static void lamp(Canvas canvas, Offset at, double r, int i, double night, {double on = 0.66}) {
    final color = lamps[i % lamps.length];
    canvas.drawCircle(
      at,
      r * (3.2 + 1.4 * night),
      Paint()
        ..shader = Gradient.radial(at, r * (3.2 + 1.4 * night),
            [color.withValues(alpha: (0.3 + 0.35 * night) * on), color.withValues(alpha: 0)]),
    );
    canvas
      ..drawCircle(at, r, Paint()..color = Color.lerp(Color.lerp(color, const Color(0xFF2A1F3A), 0.35), color, on)!)
      ..drawCircle(at + Offset(-r * 0.25, -r * 0.3), r * 0.38, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.35 + 0.5 * on));
  }

  /// A present standing at [foot]; [kind] chooses its paper.
  void _gift(Canvas canvas, SceneLight light, Offset foot, double wide, double tall, int kind) {
    final (paper, ribbon) = switch (kind % 3) {
      0 => (light.land(0xFF8E3548, 0xFFE2453F, warmth: 0.4), light.land(0xFFC9B27C, 0xFFFFE08A, warmth: 0.4)),
      1 => (light.land(0xFF2F6E66, 0xFF2FA36B, warmth: 0.4), light.land(0xFFB9C4E4, 0xFFFFFFFF, warmth: 0.4)),
      _ => (light.land(0xFF3E5EA4, 0xFF4E9BE6, warmth: 0.4), light.land(0xFFC06A78, 0xFFFF7A6B, warmth: 0.4)),
    };
    final box = Rect.fromLTWH(foot.dx - wide / 2, foot.dy - tall, wide, tall), tie = Paint()..color = ribbon;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(0.5)), Paint()..color = paper)
      ..drawRect(Rect.fromLTRB(box.left, box.top, box.right, box.top + tall * 0.2), Paint()..color = const Color(0xFF1A1030).withValues(alpha: 0.12))
      ..drawRect(Rect.fromCenter(center: box.center, width: wide * 0.17, height: tall), tie)
      ..drawOval(Rect.fromCenter(center: Offset(foot.dx - wide * 0.17, box.top - tall * 0.09), width: wide * 0.32, height: tall * 0.24), tie)
      ..drawOval(Rect.fromCenter(center: Offset(foot.dx + wide * 0.17, box.top - tall * 0.09), width: wide * 0.32, height: tall * 0.24), tie);
  }

  /// The snowman turns his head to whoever comes near.
  void _snowperson(Canvas canvas, SceneLight light, double t, Offset? look) {
    final white = Paint()..color = light.land(0xFFA6B7DD, 0xFFFFFFFF, warmth: 1.2), shade = Paint()..color = light.land(0xFF7C90C0, 0xFFD9E6F3, warmth: 1.2);
    final coal = Paint()..color = const Color(0xFF26263E), red = Paint()..color = light.land(0xFF93394C, 0xFFE2453F, warmth: 0.4);
    final arm = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.85
      ..color = light.land(0xFF3B2C40, 0xFF7C523C);
    void ball(double y, double r) => canvas
      ..drawCircle(Offset(0, y), r, shade)
      ..drawCircle(Offset(-r * 0.1, y - r * 0.08), r * 0.9, white);
    canvas
      ..save()
      ..translate(_snowman.dx, _snowman.dy)
      ..scale(u * 0.94)
      ..drawOval(const Rect.fromLTRB(-9.4, -1.6, 9.4, 1.8), Paint()..color = const Color(0xFF16284F).withValues(alpha: 0.16))
      ..drawPath(
          Path()
            ..moveTo(6, -13)
            ..quadraticBezierTo(9.6, -14.4, 11.6, -18.4 + 0.8 * wave(t, 6))
            ..moveTo(10.4, -15.9)
            ..lineTo(13.2, -16.6),
          arm)
      ..drawPath(
          Path()
            ..moveTo(-6, -13)
            ..quadraticBezierTo(-9.6, -11.6, -12, -13.8)
            ..moveTo(-10.2, -12.6)
            ..lineTo(-12.2, -10.8),
          arm);
    ball(-6, 7.2);
    ball(-14.6, 5.4);
    canvas
      ..drawCircle(const Offset(0.6, -12.6), 0.6, coal)
      ..drawCircle(const Offset(0.7, -15.4), 0.6, coal);
    final turn = look == null ? 0.7 * wave(t, 13) : ((look.dx - _snowman.dx) / (70 * u)).clamp(-1.0, 1.0);
    ball(-21.4, 4.2);
    canvas
      // Scarf, face and hat; the face goes where he looks.
      ..drawRRect(RRect.fromLTRBR(-4.3, -19, 4.3, -16.9, const Radius.circular(1)), red)
      ..drawRRect(RRect.fromLTRBR(1.3, -18.2, 3.5, -12.4 + 0.4 * wave(t, 4.4), const Radius.circular(0.7)), red)
      ..drawCircle(Offset(-1.5 + turn * 1.5, -22.5), 0.62, coal)
      ..drawCircle(Offset(1.5 + turn * 1.5, -22.5), 0.62, coal)
      ..drawPath(
          Path()
            ..moveTo(turn * 1.7, -21.9)
            ..lineTo(turn * 1.7 + (turn >= 0 ? 4.6 : -4.6), -20.7)
            ..lineTo(turn * 1.7, -20.4)
            ..close(),
          Paint()..color = light.land(0xFFC4763E, 0xFFFF8E2E, warmth: 0.3))
      ..drawRRect(RRect.fromLTRBR(-4.9, -25.6, 4.9, -24.5, const Radius.circular(0.5)), coal)
      ..drawRRect(RRect.fromLTRBR(-3.1, -30.4, 3.1, -25, const Radius.circular(0.7)), coal)
      ..drawRect(const Rect.fromLTRB(-3.1, -26.8, 3.1, -25.6), red)
      ..restore();
  }

  void _glitter(Canvas canvas, SceneLight light, double t) {
    for (final (at, phase) in _glints) {
      final s = math.pow(math.max(0, wave(t, 7, phase)), 6) * 1.5 * u;
      if (s < 0.2) continue;
      canvas.drawPath(
        Path()
          ..moveTo(at.dx, at.dy - s)
          ..quadraticBezierTo(at.dx, at.dy, at.dx + s, at.dy)
          ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + s)
          ..quadraticBezierTo(at.dx, at.dy, at.dx - s, at.dy)
          ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - s)
          ..close(),
        Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.9),
      );
    }
  }

  /// Snow in three depths: small and slow far off, bigger and quicker near.
  void _snowfall(Canvas canvas, SceneLight light, double t) {
    final layers = [<Offset>[], <Offset>[], <Offset>[]];
    for (final (i, (x0, y0, own, phase)) in _flakes.indexed) {
      final near = i % 3;
      final speed = (7.5 + near * 4.5 + own * 3) * math.max(u, 0.8);
      final y = (y0 * (h + 12) + t * speed) % (h + 12) - 6;
      final x = (x0 * (w + 30) + (math.sin(t * 0.55 + phase) * (3 + near * 2) + t * (0.9 + near * 0.5)) * math.max(u, 0.8)) % (w + 30) - 15;
      // Among the words only a few, and small ones.
      if (y < spec.clear && (near > 0 || i % 6 != 0)) continue;
      layers[near].add(Offset(x, y));
    }
    for (final (near, points) in layers.indexed) {
      canvas.drawPoints(
        PointMode.points,
        points,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (calm ? 1.3 : 1.5 + near * 1.05) * math.max(u * 0.72, 0.75)
          ..color = const Color(0xFFFFFFFF).withValues(alpha: (calm ? 0.42 : 0.5 + near * 0.17) * (0.8 + 0.2 * light.night)),
      );
    }
  }

  // ── Company ─────────────────────────────────────────────────────────────

  @override
  late final List<Offset> high = [
    for (final (x, y) in const [(0.2, 0.34), (0.42, 0.14), (0.8, 0.22), (0.34, 0.56), (0.9, 0.46)])
      Offset(_x(x), lerpDouble(math.min(spec.clear + 26 * u, horizon * 0.6), horizon - 30 * u, y)!),
  ];

  @override
  late final List<Offset> low = [
    // Never right before the snowman.
    for (final (x, y) in const [(0.08, 0.35), (0.26, 0.9), (0.5, 0.6), (0.82, 0.85), (0.94, 0.4)])
      if ((_x(x) - _snowman.dx).abs() > 15 * u) Offset(_x(x), lerpDouble(horizon + 33 * u, h - 5 * u, y)!),
  ]..sort((a, b) => a.dy.compareTo(b.dy));

  @override
  void company(Canvas canvas, SceneLight light, double t, Friends friends) {
    final penguin = friends.ground;
    final on = penguin.live(t, low, pace: 25 * u, stay: 8);
    final p = penguin.way(t), glad = penguin.pleased(t);
    // A long way it goes on its belly.
    final slides = penguin.moves(t) && penguin.length > 60 * u && p > 0.14 && p < 0.9;
    final jump = glad == null || glad > 0.66 ? 0.0 : math.sin(math.pi * ((glad * 3) % 1.0)).abs() * 4.4;
    canvas.drawOval(Rect.fromCenter(center: on, width: (slides ? 19 : 12) * u, height: 2.8 * u),
        Paint()..color = const Color(0xFF16284F).withValues(alpha: 0.2));
    if (slides) {
      final back = penguin.right ? -1.0 : 1.0;
      for (var i = 0; i < 6; i++) {
        final q = (t * 2.2 + i / 6) % 1.0;
        canvas.drawCircle(on + Offset(back * (8 + q * 11) * u, -(math.sin(math.pi * q) * 5 + i % 3) * u), (1.3 - q) * u + 0.4,
            Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.85 * (1 - q)));
      }
      stand(canvas, on - Offset(0, 4.6 * u), u * 0.94, penguin.right, () => _penguin(canvas, light, t, 0, true), turn: 1.42);
    } else {
      final step = penguin.moves(t) ? math.sin(t * 2 * math.pi * 1.9) : 0.0;
      stand(canvas, on - Offset(0, jump * u), u * 0.94, penguin.right, () => _penguin(canvas, light, t, step, jump > 0), turn: step * 0.13);
    }
    hearts(canvas, on - Offset(0, 23 * u), glad);

    final sleigh = friends.air;
    final at = sleigh.live(t, high, pace: 46 * u, stay: 5, bend: 0.1, below: open + 14 * u) + Offset(0, wave(t, 5.6) * 1.8 * u);
    final flying = sleigh.moves(t), ho = sleigh.pleased(t);
    final back = sleigh.right ? -1.0 : 1.0;
    for (var i = 0; i < 12; i++) {
      // A trail of stars.
      final q = (t * 0.7 + i / 12) % 1.0;
      canvas.drawCircle(at + Offset(back * (17 + q * (flying ? 44 : 15)) * u, (2 + math.sin(i * 2.4 + t) * 3.4 + q * 5) * u), (1.25 - q * 0.9) * u,
          Paint()..color = (i.isEven ? const Color(0xFFFFE9A6) : const Color(0xFFFFFFFF)).withValues(alpha: 0.85 * (1 - q)));
    }
    if (ho != null) {
      // Presents for whoever called.
      for (var i = 0; i < 3; i++) {
        final q = ((ho * 1.35 - i * 0.16)).clamp(0.0, 1.0);
        if (q <= 0 || q >= 1) continue;
        final fall = at + Offset((-9 + i * 8) * u * -back + math.sin(q * 7 + i * 2) * 2.4 * u, (6 + q * q * 46) * u);
        canvas
          ..save()
          ..translate(fall.dx, fall.dy)
          ..scale(u * 0.82)
          ..rotate(math.sin(q * 6 + i) * 0.35)
          ..saveLayer(const Rect.fromLTRB(-8, -9, 8, 8), Paint()..color = Color.fromRGBO(255, 255, 255, math.min(1, (1 - q) * 4)));
        _gift(canvas, light, const Offset(0, 3), 7, 6, i);
        canvas
          ..restore()
          ..restore();
      }
    }
    stand(canvas, at, u * 0.86, sleigh.right, () => _sleigh(canvas, light, t, flying ? 1 : 0.35, ho != null),
        turn: flying ? -0.06 : 0.02 * wave(t, 7));
    _snowfall(canvas, light, t);
  }

  /// A penguin with a scarf and a hat, about 22 tall.
  void _penguin(Canvas canvas, SceneLight light, double t, double step, bool flaps) {
    final black = Paint()..color = light.land(0xFF1C2447, 0xFF2B3656), white = Paint()..color = light.land(0xFFB6C3E4, 0xFFFFFFFF, warmth: 0.8);
    final orange = Paint()..color = light.land(0xFFC57B42, 0xFFFF9B2F, warmth: 0.3), red = Paint()..color = light.land(0xFF9A3A4E, 0xFFE2413C, warmth: 0.4);
    void wing(double x, double turn, Paint paint) => canvas
      ..save()
      ..translate(x, -10.4)
      ..rotate(turn)
      ..drawOval(const Rect.fromLTRB(-1.5, -0.6, 1.5, 7.4), paint)
      ..restore();
    final lift = flaps ? 1.1 + 0.5 * math.sin(t * 15) : 0.24 + 0.1 * step;
    canvas
      ..drawOval(Rect.fromCenter(center: Offset(-1.9 + step * 0.7, -0.5 - math.max(0, step) * 0.9), width: 4.4, height: 1.8), orange)
      ..drawOval(Rect.fromCenter(center: Offset(2.5 - step * 0.7, -0.5 - math.max(0, -step) * 0.9), width: 4.4, height: 1.8), orange);
    wing(4.4, -lift, black);
    canvas
      ..drawOval(const Rect.fromLTRB(-5.6, -13.8, 5.6, -0.4), black)
      ..drawOval(const Rect.fromLTRB(-3, -12.2, 5.3, -0.9), white);
    wing(-3.8, lift, black);
    canvas
      ..drawCircle(const Offset(0.6, -15.2), 4.5, black)
      ..drawOval(const Rect.fromLTRB(-0.8, -17.8, 5, -12), white)
      ..drawPath(
          Path()
            ..moveTo(4.2, -15.9)
            ..lineTo(8.3, -14.6)
            ..lineTo(4.2, -13.5)
            ..close(),
          orange)
      ..drawCircle(const Offset(2.9, -16.1), 0.78, Paint()..color = const Color(0xFF14172E))
      ..drawCircle(const Offset(3.2, -16.4), 0.26, Paint()..color = const Color(0xFFFFFFFF))
      ..drawCircle(const Offset(1.4, -14), 0.85, Paint()..color = const Color(0xFFFF8C8C).withValues(alpha: 0.5))
      ..drawRRect(RRect.fromLTRBR(-4.2, -12.3, 5, -10.1, const Radius.circular(1.1)), red)
      ..drawRRect(RRect.fromLTRBR(-4.6, -11.4, -2.4, -5.8 + 0.5 * wave(t, 3.7), const Radius.circular(0.8)), red)
      ..drawPath(
          Path()
            ..moveTo(-3.6, -18)
            ..quadraticBezierTo(-1.6, -23.6, -6.8, -23.4 + 0.5 * wave(t, 4.1))
            ..quadraticBezierTo(1.4, -26.2, 4.6, -18.6)
            ..close(),
          red)
      ..drawRRect(RRect.fromLTRBR(-4.4, -19.4, 5.2, -17.2, const Radius.circular(1.1)), Paint()..color = light.land(0xFFC3CEEA, 0xFFFFFFFF, warmth: 0.4))
      ..drawCircle(Offset(-7.1, -22.9 + 0.5 * wave(t, 4.1)), 1.5, Paint()..color = light.land(0xFFC3CEEA, 0xFFFFFFFF, warmth: 0.4));
  }

  /// Santa on his way with one reindeer, about 45 long.
  void _sleigh(Canvas canvas, SceneLight light, double t, double hurry, bool waves) {
    final red = Paint()..color = light.land(0xFFA83A4C, 0xFFDF3B38, warmth: 0.3), deep = Paint()..color = light.land(0xFF7E2B40, 0xFFB42A31, warmth: 0.3);
    final white = Paint()..color = light.land(0xFFC6D0EC, 0xFFFFFFFF, warmth: 0.4), skin = Paint()..color = light.land(0xFFC99A8C, 0xFFFFD2B4, warmth: 0.3);
    final coat = Paint()..color = light.land(0xFF6D4E52, 0xFFB0764A, warmth: 0.4), dark = Paint()..color = light.land(0xFF523A46, 0xFF87563A, warmth: 0.4);
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.95
      ..color = light.land(0xFFD8B06A, 0xFFF2BC48, warmth: 0.3);
    canvas
      ..save()
      ..translate(-10, 3);
    // Reindeer first, then the reins, then the sleigh.
    final run = t * 2 * math.pi * (0.5 + 1.0 * hurry);
    void leg(double x, double phase, Paint paint) {
      final s = math.sin(run + phase) * (0.35 + 0.4 * hurry);
      canvas
        ..save()
        ..translate(x, -4)
        ..rotate(s)
        ..drawRRect(RRect.fromLTRBR(-0.75, 0, 0.75, 4.2, const Radius.circular(0.6)), paint)
        ..translate(0, 3.8)
        ..rotate(-s * 1.2 + 0.25)
        ..drawRRect(RRect.fromLTRBR(-0.6, 0, 0.6, 3.6, const Radius.circular(0.5)), paint)
        ..restore();
    }

    leg(18.4, 0.6, dark);
    leg(26, 3.5, dark);
    leg(19.8, 2.3, coat);
    leg(27.2, 5.2, coat);
    canvas
      ..drawPath(
          Path()
            ..moveTo(16.4, -7.4)
            ..cubicTo(17.4, -9.8, 22, -9.2, 25, -9)
            ..cubicTo(27.6, -9.2, 29.2, -11.8, 30, -14.4)
            ..quadraticBezierTo(31.6, -16.6, 33.6, -15.4)
            ..quadraticBezierTo(36.2, -14.2, 37.2, -12.6)
            ..quadraticBezierTo(36.8, -11, 34, -11.2)
            ..quadraticBezierTo(32.8, -11, 32.4, -9.8)
            ..cubicTo(31.4, -6.6, 30.2, -3.6, 27.4, -3)
            ..cubicTo(24, -2.4, 20, -2.6, 18, -3)
            ..cubicTo(16.2, -3.6, 15.8, -5.6, 16.4, -7.4)
            ..close(),
          coat)
      ..drawCircle(const Offset(16.2, -7.2), 1.2, white)
      ..drawPath(
          Path()
            ..moveTo(31.2, -15.4)
            ..cubicTo(29.6, -17.8, 29.6, -20.4, 31.4, -22.6)
            ..moveTo(30.2, -19)
            ..quadraticBezierTo(28.4, -19.4, 27.6, -21)
            ..moveTo(32.6, -15.6)
            ..cubicTo(32.8, -18.2, 34.2, -20.4, 36.4, -21.4)
            ..moveTo(33.6, -18.6)
            ..quadraticBezierTo(35.4, -18.2, 36.6, -19),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 0.9
            ..color = light.land(0xFF8B7680, 0xFFDDBB8C, warmth: 0.4))
      ..drawCircle(const Offset(33.4, -13.9), 0.6, Paint()..color = const Color(0xFF231A2C))
      ..drawLine(const Offset(29.2, -9.4), const Offset(32.6, -8.6), gold..strokeWidth = 1.5)
      ..drawCircle(const Offset(31.4, -7.6), 0.9, Paint()..color = const Color(0xFFFFD75E));
    glow(canvas, const Offset(37.2, -12.6), 6.4, const Color(0xFFFF5A4A), 0.45 + 0.4 * light.night);
    canvas
      ..drawCircle(const Offset(37.1, -12.7), 1.25, Paint()..color = const Color(0xFFFF4B3E))
      ..drawPath(
          Path()
            ..moveTo(5.4, -8.6)
            ..quadraticBezierTo(16, -4.8, 29.6, -9.6),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5
            ..color = light.land(0xFF6E4A44, 0xFF8A5436))
      // The sack, with a present looking out.
      ..drawRRect(RRect.fromLTRBR(-8.6, -15.6, -4.6, -10, const Radius.circular(0.4)), Paint()..color = light.land(0xFF2F6E66, 0xFF2FA36B, warmth: 0.3))
      ..drawRect(const Rect.fromLTRB(-7.1, -15.6, -6.1, -10), white)
      ..drawPath(
          Path()
            ..moveTo(-11.2, -4)
            ..cubicTo(-13.4, -12, -8, -13.6, -6.2, -12.2)
            ..cubicTo(-3.6, -13.4, -1.6, -8, -2.4, -4)
            ..close(),
          Paint()..color = light.land(0xFF7A6076, 0xFFC08A56, warmth: 0.4));
    // Santa himself.
    final arm = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5
      ..color = red.color;
    canvas
      ..drawOval(const Rect.fromLTRB(-2.4, -11.6, 5.2, -1.6), red)
      ..drawRect(const Rect.fromLTRB(-2.2, -5.6, 5, -4.4), Paint()..color = const Color(0xFF2A2036));
    waves
        ? canvas.drawLine(const Offset(3, -9), Offset(6.4 + math.sin(t * 9) * 1.3, -14.6), arm)
        : canvas.drawLine(const Offset(2.6, -8.8), const Offset(6, -8), arm);
    canvas
      ..drawCircle(waves ? Offset(6.6 + math.sin(t * 9) * 1.3, -15.2) : const Offset(6.6, -8), 1.15, white)
      ..drawCircle(const Offset(1.8, -14), 2.7, skin)
      ..drawPath(
          Path()
            ..moveTo(-0.8, -14)
            ..quadraticBezierTo(-1.4, -9.8, 2.6, -9.4)
            ..quadraticBezierTo(5.8, -10.4, 4.7, -13.4)
            ..quadraticBezierTo(3.4, -12.6, 1.8, -13)
            ..quadraticBezierTo(0.4, -13.2, -0.8, -14)
            ..close(),
          white)
      ..drawCircle(const Offset(3, -14.7), 0.42, Paint()..color = const Color(0xFF231A2C))
      ..drawCircle(const Offset(4.3, -13.7), 0.62, Paint()..color = light.land(0xFFC77E78, 0xFFF59E8C))
      ..drawPath(
          Path()
            ..moveTo(-1, -15.8)
            ..quadraticBezierTo(-1, -20.2, -5.8, -18.6 + 0.6 * wave(t, 3.1))
            ..quadraticBezierTo(0.2, -23, 4.8, -16.2)
            ..close(),
          red)
      ..drawRRect(RRect.fromLTRBR(-1.6, -17, 5.2, -15.1, const Radius.circular(0.95)), white)
      ..drawCircle(Offset(-6, -18.2 + 0.6 * wave(t, 3.1)), 1.3, white);
    // The sleigh before him.
    final body = Path()
      ..moveTo(-12.6, -8.4)
      ..cubicTo(-13.6, -1, -9.4, 1.6, -4, 1.6)
      ..lineTo(5.6, 1.6)
      ..cubicTo(10.4, 1.4, 11.8, -2.4, 10.6, -6.6)
      ..cubicTo(9.6, -9, 7.4, -7.4, 8.4, -5.6)
      ..cubicTo(8.2, -3.8, 4.6, -4, 0.4, -4.2)
      ..cubicTo(-4.6, -4.4, -8, -5.4, -9.4, -8.6)
      ..quadraticBezierTo(-11, -10.4, -12.6, -8.4)
      ..close();
    canvas
      ..drawPath(body, red)
      ..save()
      ..clipPath(body)
      ..drawRect(const Rect.fromLTRB(-14, -0.6, 13, 3), deep)
      ..restore()
      ..drawPath(
          Path()
            ..moveTo(-9, -2.4)
            ..quadraticBezierTo(-1, 0, 8.6, -2),
          gold..strokeWidth = 0.7)
      ..drawPath(
          Path()
            ..moveTo(-6.4, 1.6)
            ..lineTo(-7, 4.4)
            ..moveTo(4.4, 1.6)
            ..lineTo(5, 4.4)
            ..moveTo(-12, 4.6)
            ..lineTo(8.6, 4.6)
            ..quadraticBezierTo(13.6, 4.4, 13, -0.4),
          gold..strokeWidth = 1.05)
      ..restore();
  }
}
