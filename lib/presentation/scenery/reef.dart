import 'dart:math' as math;
import 'dart:ui';

import 'art.dart';
import 'light.dart';

/// Under the sea: the sun comes down through the water, kelp sways, and a few
/// fish and a turtle go their way. After dark the jellyfish glow.
class ReefArt extends SceneArt {
  ReefArt(super.spec) {
    final r = math.Random(21);
    // Kelp in clumps, taller towards the sides: the middle stays open water.
    var x = -4 * u;
    while (x < w + 6 * u) {
      final side = math.pow((x / w - 0.5).abs() * 2, 1.5).toDouble();
      for (var i = 0, n = 2 + r.nextInt(3); i < n; i++) {
        final tall = math.min(horizon - spec.clear, 118 * u) * (0.22 + 0.24 * r.nextDouble() + 0.34 * side);
        _kelp.add((x, tall, r.nextDouble() * 6, i.isEven));
        x += (5 + r.nextDouble() * 6) * u;
      }
      x += (34 + r.nextDouble() * 70 + 50 * (1 - side)) * u;
    }
    var kind = 0;
    for (var cx = 30 * u; cx < w; cx += (46 + r.nextDouble() * 52) * u) {
      final foot = _sand.at(cx) + 3 * u;
      switch (kind++ % 3) {
        case 0:
          _branch(_pink, Offset(cx, foot), -math.pi / 2, (8.5 + r.nextDouble() * 3) * u, 3);
        case 1:
          for (final (dx, tall, wide) in const [(-6.5, 11.0, 5.2), (0.0, 17.0, 6.0), (6.6, 13.0, 5.0)]) {
            final t = tall * (0.85 + 0.3 * r.nextDouble()) * u, half = wide * u / 2, tx = cx + dx * u;
            _tubes.addRRect(RRect.fromLTRBR(tx - half, foot - t, tx + half, foot + 2 * u, Radius.circular(half)));
            _mouths.addOval(Rect.fromCenter(
                center: Offset(tx, foot - t + half * 0.72), width: half * 1.15, height: half * 0.72));
          }
        default:
          final rad = (6.5 + r.nextDouble() * 3.5) * u;
          _domes.addArc(Rect.fromCircle(center: Offset(cx, foot), radius: rad), math.pi, math.pi);
          for (final k in const [0.34, 0.66]) {
            _domeLines.addArc(Rect.fromCircle(center: Offset(cx, foot), radius: rad * k), math.pi, math.pi);
          }
      }
    }
    // Ripples and pebbles in the sand, and here and there a starfish.
    for (var gx = 8 * u; gx < w; gx += (13 + r.nextDouble() * 22) * u) {
      final gy = lerpDouble(horizon + 17 * u, h - 5 * u, r.nextDouble())!;
      if (gy > h - 3 * u) continue;
      switch (r.nextInt(5)) {
        case 0:
          _pebbles.addOval(Rect.fromCenter(
              center: Offset(gx, gy), width: (3.4 + r.nextDouble() * 3) * u, height: (1.9 + r.nextDouble()) * u));
        case 1 when _stars.length < w / (260 * u):
          _stars.add(Offset(gx, gy));
        default:
          final l = (7 + r.nextDouble() * 9) * u;
          _ripples
            ..moveTo(gx - l / 2, gy)
            ..quadraticBezierTo(gx - l / 4, gy - 1.5 * u, gx, gy)
            ..quadraticBezierTo(gx + l / 4, gy + 1.5 * u, gx + l / 2, gy);
      }
    }
    for (var i = 0; i < math.max(5, w / (110 * u)); i++) {
      _bubbles.add((r.nextDouble() * w, r.nextDouble(), 0.9 + r.nextDouble() * 1.7, r.nextDouble() * 6));
    }
  }

  static const _top = (0xFF0D3458, 0xFF2A4380, 0xFF52608F, 0xFF20749C, 0xFF0E72A4, 0xFF7C4F86);
  /// The sky where words stand: dark enough for white ones at any hour.
  static const words = (0xFF0A2645, 0xFF1F3468, 0xFF35628F, 0xFF18709D, 0xFF0D6CA0, 0xFF46508E);
  static const _low = (0xFF061B34, 0xFF11254C, 0xFF174C74, 0xFF0C5684, 0xFF0A5488, 0xFF1A3A6C);

  final _kelp = <(double, double, double, bool)>[];
  final _bubbles = <(double, double, double, double)>[];
  final _pink = Path(), _tubes = Path(), _mouths = Path(), _domes = Path(), _domeLines = Path();
  final _ripples = Path(), _pebbles = Path(), _stars = <Offset>[];

  late final _farRocks = Ridge(horizon - 9 * u, 13 * u, 260 * u, 2.2);
  late final _rocks = Ridge(horizon + 1 * u, 8 * u, 190 * u, 0.2);
  late final _sand = Ridge(horizon + 9 * u, 3.2 * u, 240 * u, 1.1);

  static void _branch(Path path, Offset from, double angle, double length, int left) {
    final to = from + Offset(math.cos(angle), math.sin(angle)) * length;
    path
      ..moveTo(from.dx, from.dy)
      ..lineTo(to.dx, to.dy);
    if (left == 0) return;
    _branch(path, to, angle - 0.52, length * 0.7, left - 1);
    _branch(path, to, angle + 0.46, length * 0.74, left - 1);
  }

  @override
  void draw(Canvas canvas, SceneLight light, double t) {
    sky(canvas, light, _top, words, _low, bottom: h);
    _sunbeams(canvas, light, t);

    final water = light.tint(_low);
    under(canvas, _farRocks, blend(light.land(0xFF0E2E4E, 0xFF2F83A8, warmth: 0.5), water, 0.35));
    _school(canvas, light, t);
    under(canvas, _rocks, blend(light.land(0xFF0C2743, 0xFF1D6A8C, warmth: 0.5), water, 0.12));
    _turtle(canvas, light, t);

    _plants(canvas, light, t);
    under(canvas, _sand, light.land(0xFF27455F, 0xFFD8CB9C, warmth: 0.6), light.land(0xFF10253F, 0xFF5F9AA0, warmth: 0.6));
    if (h - horizon > 24 * u) _bed(canvas, light);
    _corals(canvas, light);
    if (!calm) _jellyfish(canvas, light, t);
    _rising(canvas, light, t);
  }

  /// The sun (or the moon) seen from below: a bright place on the surface,
  /// moving with the hours, with its rays leaning the other way.
  void _sunbeams(Canvas canvas, SceneLight light, double t) {
    final along = light.sky.sunAt ?? light.sky.moonAt;
    if (along == null) return;
    final x = at(along).dx;
    final high = 0.35 + 0.65 * math.sin(math.pi * along);
    final strength = (light.sky.isUp ? high : 0.42 * light.night) * (calm ? 0.55 : 1);
    final color = light.sky.isUp
        ? blend(const Color(0xFFE9FBFF), const Color(0xFFFFD9B0), light.warm)
        : const Color(0xFFBFD6FF);
    canvas
      ..save()
      ..translate(x, 0)
      ..scale(1.6, 1);
    // Where a title stands up there, only a wide, soft glow.
    final open = !calm && spec.clear == 0;
    glow(canvas, Offset.zero, 62 * u, color, (open || calm ? 0.5 : 0.1) * strength);
    if (open) glow(canvas, Offset(0, -2 * u), (19 + 1.6 * wave(t, 6)) * u, color, 0.85 * strength);
    canvas.restore();
    final lean = (0.5 - along) * 110 * u;
    for (final (i, (dx, wide, a)) in const [(-46.0, 13.0, 0.75), (-20.0, 20.0, 1.0), (7.0, 12.0, 0.8), (26.0, 24.0, 0.9), (56.0, 14.0, 0.6)].indexed) {
      final shine = a * strength * (0.62 + 0.38 * wave(t, 9.0 + i * 1.7, i * 2.1));
      for (final (k, share) in const [(1.0, 0.45), (0.5, 0.55)]) {
        final from = x + (dx * 0.42 + wave(t, 17, i * 1.3) * 3) * u, to = x + dx * 1.5 * u + lean;
        final half = wide * k * u / 2;
        canvas.drawPath(
          Path()
            ..moveTo(from - half * 0.55, 0)
            ..lineTo(from + half * 0.55, 0)
            ..lineTo(to + half * 1.7, h * 0.95)
            ..lineTo(to - half * 1.7, h * 0.95)
            ..close(),
          Paint()
            ..shader = Gradient.linear(
              Offset.zero,
              Offset(0, h * 0.95),
              // Brightest below the words.
              [for (final a in open || calm ? const [0.3, 0.0] : const [0.04, 0.07, 0.3, 0.0]) color.withValues(alpha: a * shine * share)],
              open || calm ? null : [0, math.min(0.5, spec.clear / h), math.min(0.7, spec.clear / h + 0.16), 1],
            ),
        );
      }
    }
  }

  void _plants(Canvas canvas, SceneLight light, double t) {
    final stem = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.7 * u;
    final front = light.land(0xFF10443F, 0xFF23805F, warmth: 0.5), back = light.land(0xFF0D3440, 0xFF1C6A66, warmth: 0.5);
    for (final (x0, tall, phase, near) in _kelp) {
      final color = near ? front : back;
      final foot = _sand.at(x0) + 4 * u;
      final n = math.max(4, (tall / (6.2 * u)).round());
      Offset point(double p) =>
          Offset(x0 + (wave(t, 11, phase + p * 2.6) * 7 + wave(t, 6.5, phase * 2 + p * 4) * 1.6) * u * p, foot - p * tall);
      final line = Path()..moveTo(x0, foot);
      final leaves = Path();
      for (var i = 1; i <= n; i++) {
        final p = i / n, a = point(p);
        line.lineTo(a.dx, a.dy);
        final reach = (8.5 - 4.5 * p) * u * (i.isEven ? 1 : -1);
        final flutter = wave(t, 5, phase + i) * 1.2 * u;
        leaves
          ..moveTo(a.dx, a.dy + 1.6 * u)
          ..quadraticBezierTo(a.dx + reach * 0.45, a.dy + 2.4 * u, a.dx + reach, a.dy - 4.6 * u + flutter)
          ..quadraticBezierTo(a.dx + reach * 0.3, a.dy - 3.4 * u, a.dx, a.dy + 1.6 * u);
      }
      canvas
        ..drawPath(line, stem..color = color)
        ..drawPath(leaves, Paint()..color = color);
    }
  }

  void _bed(Canvas canvas, SceneLight light) {
    canvas
      ..drawPath(
          _ripples,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 0.9 * u
            ..color = light.land(0xFF35566F, 0xFFF4EBC4, warmth: 0.5).withValues(alpha: 0.42))
      ..drawPath(_pebbles, Paint()..color = light.land(0xFF35506A, 0xFFA9A88C, warmth: 0.5).withValues(alpha: 0.7));
    final star = Paint()..color = light.land(0xFF7E4A58, 0xFFF98E63, warmth: 0.4);
    for (final (i, at) in _stars.indexed) {
      final r = 4.6 * u;
      final path = Path();
      for (var k = 0; k < 10; k++) {
        final a = k * math.pi / 5 + i * 0.7, d = k.isEven ? r : r * 0.44;
        final p = at + Offset(math.cos(a) * d, math.sin(a) * d * 0.72);
        k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path..close(), star);
    }
  }

  void _corals(Canvas canvas, SceneLight light) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPath(_pink, line
        ..strokeWidth = 2.7 * u
        ..color = light.land(0xFF7A3B63, 0xFFFF8379, warmth: 0.4))
      ..drawPath(_tubes, Paint()..color = light.land(0xFF553A80, 0xFFB98AE6, warmth: 0.4))
      ..drawPath(_mouths, Paint()..color = light.land(0xFF35235A, 0xFF7A4FB0, warmth: 0.4))
      ..drawPath(_domes, Paint()..color = light.land(0xFF6B4A4E, 0xFFFFB566, warmth: 0.4))
      ..drawPath(_domeLines, line
        ..strokeWidth = 1.1 * u
        ..color = light.land(0xFF4C3340, 0xFFDD8A3E, warmth: 0.4));
  }

  /// One fish, nose to the right, about 20 long.
  static Path _fish(double wag) => Path()
    ..moveTo(10, 0)
    ..cubicTo(6, -5.4, -1, -6, -6.4, -1.2)
    ..quadraticBezierTo(-9.5, -4.6 + wag, -12.4, -5.6 + wag * 1.6)
    ..quadraticBezierTo(-10.6, 0 + wag, -12.4, 5.2 + wag * 1.6)
    ..quadraticBezierTo(-9.5, 4 + wag, -6.4, 1.2)
    ..cubicTo(-1, 6, 6, 5.4, 10, 0)
    ..close();

  static const _shoal = [
    (0.0, 0.0, 1.0), (-19.0, -7.0, 0.92), (-17.0, 9.0, 0.95), (-37.0, 1.0, 0.86), (-39.0, -13.0, 0.8),
    (-55.0, 10.0, 0.84), (-59.0, -5.0, 0.76), (-76.0, 3.0, 0.72),
  ];

  void _school(Canvas canvas, SceneLight light, double t) {
    final paint = Paint()
      ..color = light.land(0xFF6E8FC2, 0xFFFFD37A, warmth: 0.5).withValues(alpha: calm ? 0.42 : 0.92);
    final span = w + 220 * u;
    final head = (w * 0.46 + t * 5.2 * u) % span - 60 * u;
    for (final (i, (dx, dy, k)) in _shoal.indexed) {
      final x = head + dx * u + wave(t, 7 + i % 3, i * 1.0) * 2.2 * u;
      final y = up(0.5) + dy * u + wave(t, 13, x / (90 * u)) * 5 * u + wave(t, 5 + i % 4, i * 2.0) * 1.2 * u;
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(wave(t, 13, x / (90 * u) + 1.4) * 0.09)
        ..scale(u * 0.58 * k);
      canvas.drawPath(_fish(wave(t, 1.5, i * 1.7) * 2), paint);
      canvas.restore();
    }
  }

  void _turtle(Canvas canvas, SceneLight light, double t) {
    final span = w + 200 * u;
    // The other way from the fish, higher up, and unhurried.
    final x = w + 90 * u - (w * 0.62 + t * 3.1 * u) % span;
    final y = up(calm ? 0.42 : (spec.clear > 0 ? 0.24 : 0.33)) + wave(t, 15) * 4.5 * u;
    // Behind words it keeps close to the colour of the water.
    Color tone(int night, int noon) {
      final c = light.land(night, noon, warmth: 0.5);
      return calm ? blend(c, light.tint(words), 0.6) : c;
    }

    final shell = tone(0xFF2E5668, 0xFF3F9A6B), lit = tone(0xFF3C6A78, 0xFF66BD7E);
    final skin = tone(0xFF587A8E, 0xFFB6DB93), under = tone(0xFF486A80, 0xFF93C07C);
    final stroke = wave(t, 5.4);
    canvas
      ..save()
      ..translate(x, y)
      ..scale(-u * 0.92, u * 0.92)
      ..rotate(-0.09 + stroke * 0.03);
    void flipper(Offset at, double angle, double long, double wide, Color color) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle);
      canvas.drawPath(
        Path()
          ..moveTo(wide * 0.5, 0)
          ..quadraticBezierTo(wide * 0.62, long * 0.55, -wide * 0.35, long)
          ..quadraticBezierTo(-wide * 0.72, long * 0.5, -wide * 0.45, 0)
          ..close(),
        Paint()..color = color,
      );
      canvas.restore();
    }

    flipper(const Offset(8, 1), 0.32 - stroke * 0.42, 15, 6.4, under);
    flipper(const Offset(-10, 1.5), 1.0 + stroke * 0.22, 8.5, 4.6, under);
    canvas
      ..drawPath(
          Path()
            ..moveTo(9, -3.4)
            ..cubicTo(13, -7.4, 21.5, -8.6, 22.4, -3.6)
            ..cubicTo(22.8, 0.4, 14, 2.4, 9, 2)
            ..close(),
          Paint()..color = skin)
      ..drawCircle(const Offset(18.8, -4.4), 0.95, Paint()..color = const Color(0xFF16323A))
      ..drawPath(
          Path()
            ..moveTo(-14.5, 1.4)
            ..quadraticBezierTo(0, 7.4, 13, 0.6)
            ..lineTo(12, -1)
            ..lineTo(-14, -0.4)
            ..close(),
          Paint()..color = skin)
      ..drawPath(
          Path()
            ..moveTo(-15, 0.9)
            ..cubicTo(-12, -11.6, 8, -14.6, 13.6, -0.4)
            ..quadraticBezierTo(0, 4.4, -15, 0.9)
            ..close(),
          Paint()..color = shell);
    final plate = Paint()..color = lit;
    for (final (cx, cy, a, b) in const [(-7.6, -3.4, 2.9, 2.5), (-0.6, -5.6, 3.3, 2.9), (6.4, -3.6, 2.8, 2.5)]) {
      canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: a * 2, height: b * 2), plate);
    }
    flipper(const Offset(6, 1.6), 0.72 + stroke * 0.42, 17, 6.8, skin);
    canvas.restore();
  }

  void _jellyfish(Canvas canvas, SceneLight light, double t) {
    if (light.night < 0.2) return;
    for (final (i, (at, depth, k, color)) in const [
      (0.30, 0.46, 1.0, Color(0xFFFF9FD0)),
      (0.41, 0.24, 0.66, Color(0xFF9FC4FF)),
      (0.72, 0.52, 0.8, Color(0xFFC7A6FF)),
    ].indexed) {
      final x = lerpDouble(spec.sunLeft, spec.sunRight, at)! + wave(t, 31, i * 2.0) * 10 * u;
      final y = up(depth) + wave(t, 19 + i * 3.0, i * 1.4) * 6 * u;
      final beat = wave(t, 4.6, i * 1.9);
      glow(canvas, Offset(x, y - 3 * u * k), 26 * u * k, color, 0.42 * light.night);
      canvas
        ..save()
        ..translate(x, y)
        ..scale(u * k * (1 + beat * 0.06), u * k * (1 - beat * 0.07));
      final arms = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.05
        ..color = color.withValues(alpha: 0.6 * light.night);
      for (final (j, ax) in const [-5.0, -1.8, 1.8, 5.0].indexed) {
        final s = wave(t, 5.2, i + j * 1.1) * 2.6;
        canvas.drawPath(
          Path()
            ..moveTo(ax, 0)
            ..cubicTo(ax - 2 - s, 5, ax + 2 + s, 10, ax - s * 0.8, 15.5 - (j % 2) * 2.5),
          arms,
        );
      }
      canvas.drawPath(
        Path()
          ..moveTo(-8, 0.4)
          ..cubicTo(-8.6, -13.5, 8.6, -13.5, 8, 0.4)
          ..quadraticBezierTo(5.4, 2.4, 4, 0.2)
          ..quadraticBezierTo(2, 2.6, 0, 0.2)
          ..quadraticBezierTo(-2, 2.6, -4, 0.2)
          ..quadraticBezierTo(-5.4, 2.4, -8, 0.4)
          ..close(),
        Paint()..color = color.withValues(alpha: 0.82 * light.night),
      );
      canvas.drawOval(const Rect.fromLTRB(-4.6, -8.4, 1.4, -4),
          Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.35 * light.night));
      canvas.restore();
    }
  }

  void _rising(Canvas canvas, SceneLight light, double t) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75 * math.max(u, 0.75);
    for (final (x0, start, r, phase) in _bubbles) {
      final p = (start + t / (20 + r * 4)) % 1.0;
      final y = lerpDouble(horizon + 8 * u, -4 * u, p)!;
      final fade = math.min(1.0, math.min(p, 1 - p) * 6);
      canvas.drawCircle(
        Offset(x0 + wave(t, 4.4, phase) * 1.8 * u, y),
        r * u * (0.75 + 0.45 * p),
        paint..color = const Color(0xFFE6FAFF).withValues(alpha: (calm ? 0.3 : 0.6) * fade),
      );
    }
  }
}
