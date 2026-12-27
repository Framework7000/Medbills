import 'dart:math' as math;
import 'dart:ui';

import 'art.dart';
import 'friends.dart';
import 'light.dart';

/// A small world far out: ridges and craters, a rocket and a dome with its
/// lights on, a ringed planet in the sky. The sun rises here at the same
/// minute as outside the shop.
class SpaceArt extends SceneArt {
  SpaceArt(super.spec) {
    final r = math.Random(8);
    for (var i = 0; i < (w / 9).round().clamp(26, 130); i++) {
      _more.add((
        Offset(r.nextDouble() * w, math.pow(r.nextDouble(), 1.15) * horizon * 0.96),
        (0.35 + r.nextDouble() * 0.5) * math.max(u, 0.7),
      ));
    }
    for (var i = 0; i < math.max(2, w / (260 * u)); i++) {
      final low = math.min(spec.clear, horizon * 0.6) + (0.08 + r.nextDouble() * 0.5) * (horizon - math.min(spec.clear, horizon * 0.6));
      _sparks.add((Offset(r.nextDouble() * w, low), 2.6 + r.nextDouble() * 2.2, r.nextDouble() * 6));
    }
    for (var x = 18 * u; x < w; x += (30 + r.nextDouble() * 46) * u) {
      final y = lerpDouble(horizon + 13 * u, h - 5 * u, r.nextDouble())!;
      if (y < horizon + 24 * u && x > _domes - 34 * u && x < _x(0.61) + 22 * u) continue;
      _craters.add(Rect.fromCenter(
          center: Offset(x, math.min(y, h - 4 * u)), width: (9 + r.nextDouble() * 15) * u, height: (2.6 + r.nextDouble() * 2.4) * u));
    }
  }

  static const _top = (0xFF0A0922, 0xFF130D38, 0xFF1C1A4C, 0xFF14235A, 0xFF0E1D4E, 0xFF200F3A);
  /// The sky where words stand: dark enough for white ones at any hour.
  static const words = (0xFF191340, 0xFF2D1C5C, 0xFF443072, 0xFF2B4584, 0xFF20407E, 0xFF54225F);
  static const _low = (0xFF372567, 0xFF7A4290, 0xFFF0A08C, 0xFFB9A9D6, 0xFF86AEDE, 0xFFE06C80);

  final _more = <(Offset, double)>[];
  final _sparks = <(Offset, double, double)>[];
  final _craters = <Rect>[];

  late final _far = Ridge(horizon - 5 * u, 10 * u, 230 * u, 2.6);
  late final _middle = Ridge(horizon + 3 * u, 6 * u, 170 * u, 0.9);
  late final _ground = Ridge(horizon + 10 * u, 2.8 * u, 250 * u, 1.9);

  double _x(double along) => lerpDouble(spec.sunLeft, spec.sunRight, along)!;

  /// Where the domes stand: with room for their dish before the rocket.
  late final double _domes = math.min(_x(0.42), _x(0.61) - 42 * u);

  @override
  void behind(Canvas canvas, SceneLight light) {
    sky(canvas, light, _top, words, _low);
    final shown = 0.55 + 0.45 * light.night;
    final dots = Paint();
    for (final (at, r) in _more) {
      canvas.drawCircle(at, r, dots..color = const Color(0xFFE9E6FF).withValues(alpha: (calm ? 0.3 : 0.6) * shown * among(at)));
    }
    stars(canvas, shown);
  }

  @override
  List<Veil> veils(SceneLight light) => [
        Veil('nebula', Rect.fromLTRB(-10 * u, up(0.22) - sunk(0.22) - 62 * u, w + 10 * u, up(0.42) - sunk(0.42) + 62 * u),
            (canvas) => _nebula(canvas, light), (t) => (wave(t, 60) * 6 * u, sunk(0.33), 0.86 + 0.14 * wave(t, 19))),
      ];

  @override
  void twinkle(Canvas canvas, SceneLight light, double t) => twinkling(canvas, 0.55 + 0.45 * light.night, t);

  @override
  List<Hung> hung(SceneLight light) => [
        ...super.hung(light),
        if (!calm) ...[
          Hung('planet', 14.5 * u * 3, () => _planetAt, (canvas) => _planet(canvas, light)),
          Hung('home', 7.6 * u * 2.4, () => _homeAt, (canvas) => _home(canvas, light)),
        ],
      ];

  @override
  void drift(Canvas canvas, SceneLight light, double t) {
    _sparkle(canvas, 0.55 + 0.45 * light.night, t);
    _shootingStar(canvas, light, t);
    _satellite(canvas, light, t);
  }

  @override
  void land(Canvas canvas, SceneLight light) {
    final haze = light.tint(_low);
    under(canvas, _far, blend(light.land(0xFF2C2260, 0xFF7D86C6, warmth: 0.8), haze, 0.3));
    under(canvas, _middle, light.land(0xFF241C54, 0xFF666CB2, warmth: 0.8), light.land(0xFF1C1644, 0xFF565A9E, warmth: 0.8));
    under(canvas, _ground, light.land(0xFF2E2660, 0xFF9290CE, warmth: 0.8), light.land(0xFF171237, 0xFF56569A, warmth: 0.8));
    _surface(canvas, light);
    _dome(canvas, light);
    _rocket(canvas, light);
  }

  /// A slow red light on the mast of the dish.
  @override
  void alive(Canvas canvas, SceneLight light, double t, Friends? friends) {
    final blink = math.max(0.0, wave(t, 4)), at = _mast.translate(0, 0.5 * u);
    if (blink <= 0) return;
    glow(canvas, at, 5 * u, const Color(0xFFFF6B6B), 0.7 * blink);
    canvas.drawCircle(at, 1.1 * u, Paint()..color = const Color(0xFFFF8080).withValues(alpha: blink));
  }

  void _nebula(Canvas canvas, SceneLight light) {
    final k = (calm ? 0.5 : 1.0) * (0.6 + 0.4 * light.night);
    final n = math.max(1, (w / (620 * u)).round());
    for (var i = 0; i < n; i++) {
      for (final (dx, dy, color, a) in const [
        (0.30, 0.36, Color(0xFFB04FD0), 0.30),
        (0.44, 0.22, Color(0xFF4F7BFF), 0.24),
        (0.62, 0.42, Color(0xFF2FB9C6), 0.18),
      ]) {
        canvas
          ..save()
          ..translate((i + dx) * w / n, up(dy) - sunk(dy))
          ..rotate(-0.22)
          ..scale(1.9, 0.62);
        glow(canvas, Offset.zero, 78 * u, color, a * k);
        canvas.restore();
      }
    }
  }

  /// A few stars with four long points, breathing.
  void _sparkle(Canvas canvas, double shown, double t) {
    if (calm) return;
    for (final (at, size, phase) in _sparks) {
      final r = size * u * (0.75 + 0.25 * wave(t, 6.4, phase));
      canvas.drawPath(
        Path()
          ..moveTo(at.dx, at.dy - r)
          ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
          ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
          ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
          ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - r)
          ..close(),
        Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: shown * (0.6 + 0.4 * wave(t, 6.4, phase))),
      );
    }
  }

  void _shootingStar(Canvas canvas, SceneLight light, double t) {
    if (calm) return;
    const every = 38.0, lasts = 1.5;
    final now = (t + 9) % every;
    if (now > lasts) return;
    final p = now / lasts, turn = ((t + 9) ~/ every) % 4;
    final from = Offset(_x(0.28 + turn * 0.17), up(0.1 + 0.06 * turn));
    final way = Offset(74 * u, 24 * u);
    final head = from + way * (1 - (1 - p) * (1 - p)); // fast first, then slower
    final tail = head - way * (0.52 * math.sin(math.pi * p));
    canvas.drawLine(
      tail,
      head,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.5 * u
        ..shader = Gradient.linear(tail, head, [
          const Color(0x00FFFFFF),
          const Color(0xFFFFFFFF).withValues(alpha: 0.95 * math.sin(math.pi * p) * (0.5 + 0.5 * light.night)),
        ]),
    );
  }

  /// Darkens the side of a ball at [at] that is turned away from the sun.
  /// The ball is drawn around its middle.
  void _shade(Canvas canvas, SceneLight light, Offset at, double r) {
    final sun = sunNow(light) ?? moonNow(light);
    final away = sun == null ? const Offset(0.7, 0.7) : (at - sun) / math.max(1, (at - sun).distance);
    canvas
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)))
      ..drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r * 1.2)),
          Path()..addOval(Rect.fromCircle(center: -away * r * 0.5, radius: r * 1.06)),
        ),
        Paint()..color = const Color(0xFF120A33).withValues(alpha: 0.42),
      )
      ..restore();
  }

  Offset get _planetAt => Offset(_x(0.77), up(0.42));

  void _planet(Canvas canvas, SceneLight light) {
    final r = 14.5 * u;
    final ring = Rect.fromCenter(center: Offset.zero, width: r * 4, height: r * 1.12);
    final body = light.land(0xFFD98A6E, 0xFFFFC08A, warmth: 0.5), band = light.land(0xFFB96A72, 0xFFEE9A80, warmth: 0.5);
    final line = light.land(0xFFB9A2DC, 0xFFE9DCFF, warmth: 0.3);
    void half(double start) => canvas
      ..drawArc(ring, start, math.pi, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.1 * u
        ..color = line.withValues(alpha: 0.85))
      ..drawArc(ring.inflate(-3.4 * u), start, math.pi, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * u
        ..color = line.withValues(alpha: 0.5));
    glow(canvas, Offset.zero, r * 3, body, 0.2);
    canvas
      ..save()
      ..rotate(-0.36);
    half(math.pi);
    canvas
      ..drawCircle(Offset.zero, r, Paint()..color = body)
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)));
    for (final (y, tall) in const [(-0.5, 0.2), (0.0, 0.3), (0.56, 0.18)]) {
      canvas.drawOval(Rect.fromCenter(center: Offset(0, y * r), width: r * 2.6, height: tall * r * 1.4), Paint()..color = band);
    }
    canvas
      ..restore()
      ..restore();
    _shade(canvas, light, _planetAt, r);
    canvas
      ..save()
      ..rotate(-0.36);
    half(0);
    canvas.restore();
  }

  Offset get _homeAt => Offset(_x(0.10), up(0.30));

  /// The Earth, small and blue, far away.
  void _home(Canvas canvas, SceneLight light) {
    final r = 7.6 * u;
    glow(canvas, Offset.zero, r * 2.4, const Color(0xFF8CC8FF), 0.5);
    canvas
      ..drawCircle(Offset.zero, r, Paint()..color = const Color(0xFF3E8EDD))
      ..save()
      ..rotate(-0.4)
      ..scale(r)
      ..clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 1)));
    final land = Paint()..color = const Color(0xFF6CC48A), cloud = Paint()..color = const Color(0xB3FFFFFF);
    canvas
      ..drawPath(
          Path()
            ..addOval(const Rect.fromLTRB(-0.85, -0.7, -0.1, -0.05))
            ..addOval(const Rect.fromLTRB(-0.6, -0.4, 0.1, 0.3))
            ..addOval(const Rect.fromLTRB(0.3, 0.05, 0.95, 0.65))
            ..addOval(const Rect.fromLTRB(0.1, 0.35, 0.6, 0.85)),
          land)
      ..drawPath(
          Path()
            ..addOval(const Rect.fromLTRB(-0.2, -0.72, 0.85, -0.5))
            ..addOval(const Rect.fromLTRB(-0.95, 0.28, 0.15, 0.5)),
          cloud);
    canvas.restore();
    _shade(canvas, light, _homeAt, r);
  }

  void _satellite(Canvas canvas, SceneLight light, double t) {
    final span = w + 80 * u;
    final x = (w * 0.34 + t * 4.4 * u) % span - 40 * u;
    final p = x / w;
    final y = up(0.30 - 0.12 * math.sin(math.pi * p.clamp(0.0, 1.0))) + wave(t, 21) * 1.5 * u;
    final a = calm ? 0.5 : 1.0;
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(-0.30 + 0.28 * p)
      ..scale(u * 0.86);
    final frame = Paint()..color = light.land(0xFF9FA3CC, 0xFFE8ECFA, warmth: 0.4).withValues(alpha: a);
    final panel = Paint()..color = light.land(0xFF3F56A6, 0xFF4F8BE0, warmth: 0.4).withValues(alpha: a);
    final grid = Paint()
      ..strokeWidth = 0.5
      ..color = const Color(0xFFBCD4FF).withValues(alpha: 0.6 * a);
    canvas.drawRect(const Rect.fromLTRB(-15, -0.5, 15, 0.5), frame);
    for (final s in const [-1.0, 1.0]) {
      canvas.drawRRect(RRect.fromLTRBR(math.min(s * 5.4, s * 14.6), -3.2, math.max(s * 5.4, s * 14.6), 3.2, const Radius.circular(0.7)), panel);
      for (final k in const [8.4, 11.5]) {
        canvas.drawLine(Offset(s * k, -3.2), Offset(s * k, 3.2), grid);
      }
    }
    canvas
      ..drawRRect(RRect.fromLTRBR(-3.6, -4, 3.6, 4, const Radius.circular(1.4)), frame)
      ..drawCircle(const Offset(0, 5.4), 1.9, Paint()..color = const Color(0xFFFFC86E).withValues(alpha: a));
    canvas.restore();
  }

  @override
  late final List<Offset> high = [
    for (final (x, y) in const [(0.24, 0.72), (0.36, 0.3), (0.5, 0.62), (0.6, 0.26), (0.88, 0.74), (0.08, 0.76)])
      Offset(_x(x), lerpDouble(math.min(spec.clear + 22 * u, horizon * 0.6), horizon - 34 * u, y)!),
  ];

  @override
  late final List<Offset> low = [
    for (final (x, y) in const [(0.06, 0.4), (0.22, 0.9), (0.48, 0.6), (0.72, 0.2), (0.9, 0.8)])
      Offset(_x(x), lerpDouble(horizon + 26 * u, h - 6 * u, y)!),
  ]..sort((a, b) => a.dy.compareTo(b.dy));

  @override
  void company(Canvas canvas, SceneLight light, double t, Friends friends) {
    final rover = friends.ground;
    final on = rover.live(t, low, pace: 15 * u, stay: 9);
    final done = rover.pleased(t);
    canvas.drawOval(Rect.fromCenter(center: on, width: 20 * u, height: 2.8 * u),
        Paint()..color = const Color(0xFF0C0824).withValues(alpha: 0.3));
    stand(canvas, on, u * 0.95, rover.right,
        () => _drive(canvas, light, t, rover.moves(t) ? rover.way(t) * rover.length / u : 0, done));
    hearts(canvas, on - Offset(0, 17 * u), done);

    final one = friends.air;
    final at = one.live(t, high, pace: 24 * u, stay: 5, bend: 0.05, below: open + 12 * u);
    final p = one.pleased(t);
    if (one.moves(t)) {
      // Small puffs from the pack behind it.
      final back = one.right ? -1.0 : 1.0;
      for (var i = 0; i < 5; i++) {
        final q = (t * 1.6 + i / 5) % 1.0;
        canvas.drawCircle(at + Offset(back * (7 + q * 15) * u, (2 + q * 5) * u), (0.7 + q * 2.1) * u,
            Paint()..color = const Color(0xFFDCE6FF).withValues(alpha: 0.42 * (1 - q)));
      }
    }
    stand(canvas, at + Offset(0, wave(t, 7.6) * 2 * u), u * 0.98, one.right, () => _astronaut(canvas, light, t, p != null),
        turn: one.moves(t) ? 0.2 : 0.1 * wave(t, 12.4));
    hearts(canvas, at - Offset(0, 16 * u), p);
  }

  /// An astronaut out for a walk, about 28 tall, who waves back.
  void _astronaut(Canvas canvas, SceneLight light, double t, bool waves) {
    final white = light.land(0xFFB4B6DE, 0xFFFDFDFF, warmth: 0.5), grey = light.land(0xFF7E7FB4, 0xFFCDD2E8, warmth: 0.5);
    final suit = Paint()..color = white, shade = Paint()..color = grey;
    void limb(Offset a, Offset b, Offset c, double wide, Color color) => canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(b.dx, b.dy, c.dx, c.dy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = wide
            ..color = color,
        );
    final swing = wave(t, 6.2);
    limb(const Offset(-1.6, 5), const Offset(-2.6, 8), Offset(-4.4 + swing * 0.5, 11), 3.3, grey);
    limb(const Offset(-2.2, -1.6), const Offset(-6, 0), Offset(-6.6, 3.8 + swing * 0.4), 2.6, grey);
    canvas.drawRRect(RRect.fromLTRBR(-6.6, -4.6, -1.6, 5, const Radius.circular(1.6)), shade);
    limb(const Offset(1.4, 5), const Offset(2.4, 8), Offset(1.8 - swing * 0.6, 11.6), 3.4, white);
    canvas.drawRRect(RRect.fromLTRBR(-4, -4.8, 4, 6, const Radius.circular(3.2)), suit);
    // The three colours of the flag, on the chest.
    for (final (i, color) in const [Color(0xFFFF9A3C), Color(0xFFFFFFFF), Color(0xFF2FA24F)].indexed) {
      canvas.drawRect(Rect.fromLTWH(-2.6, -1.4 + i * 0.9, 2.8, 0.9), Paint()..color = blend(color, white, 0.18 + 0.2 * light.night));
    }
    // Its near arm hangs, or waves.
    waves
        ? limb(const Offset(2.4, -2.2), const Offset(6.6, -2.6), Offset(8.2 + math.sin(t * 9) * 1.8, -8.6), 2.7, white)
        : limb(const Offset(2.4, -2), const Offset(5.6, -0.4), Offset(7.2, 2.4 - swing * 0.5), 2.7, white);
    canvas
      ..drawCircle(const Offset(0.4, -9.4), 5.5, suit)
      ..drawOval(const Rect.fromLTRB(-2.4, -12.9, 5.5, -5.8), Paint()..color = light.land(0xFF2A2B5E, 0xFF2C3E70, warmth: 0.3))
      ..drawOval(const Rect.fromLTRB(-1.9, -12.4, 5, -6.3), Paint()
        ..shader = Gradient.linear(const Offset(0, -12.4), const Offset(3, -6.3), [
          light.land(0xFFB98C5E, 0xFFFFD27A, warmth: 0.3),
          light.land(0xFF6B4A78, 0xFFE8895C, warmth: 0.3),
        ]))
      ..drawOval(const Rect.fromLTRB(-0.9, -11.6, 1.5, -9.8), Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.6));
  }

  /// A small rover like the one India sent to the moon. [gone] is how far it
  /// has driven, for its wheels.
  void _drive(Canvas canvas, SceneLight light, double t, double gone, double? done) {
    final gold = light.land(0xFF9A7650, 0xFFF0BE5E, warmth: 0.4), dark = light.land(0xFF2A2450, 0xFF3C3F66, warmth: 0.4);
    final pale = light.land(0xFFA7A7D4, 0xFFF4F5FD, warmth: 0.5), blue = light.land(0xFF38508E, 0xFF3F7BD0, warmth: 0.3);
    final arm = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.9
      ..color = dark;
    // Its sail of solar cells.
    canvas
      ..drawLine(const Offset(-3.6, -7), const Offset(-3.6, -9), arm)
      ..drawRRect(RRect.fromLTRBR(-8.2, -15, 1, -8.6, const Radius.circular(0.6)), Paint()..color = pale)
      ..drawRect(const Rect.fromLTRB(-7.6, -14.4, 0.4, -9.2), Paint()..color = blue);
    final grid = Paint()
      ..strokeWidth = 0.35
      ..color = const Color(0xFFCFE2FF).withValues(alpha: 0.7);
    for (final x in const [-5.6, -3.6, -1.6]) {
      canvas.drawLine(Offset(x, -14.4), Offset(x, -9.2), grid);
    }
    canvas
      ..drawLine(const Offset(-7.6, -11.8), const Offset(0.4, -11.8), grid)
      ..drawPath(
          Path()
            ..moveTo(-6, -2)
            ..lineTo(-3, -4.4)
            ..lineTo(0, -2)
            ..moveTo(-3, -4.4)
            ..lineTo(3, -4.8)
            ..lineTo(6, -2),
          arm)
      ..drawRRect(RRect.fromLTRBR(-7.4, -8.4, 6.6, -4, const Radius.circular(1)), Paint()..color = gold);
    for (final (i, color) in const [Color(0xFFFF9A3C), Color(0xFFFFFFFF), Color(0xFF2FA24F)].indexed) {
      canvas.drawRect(Rect.fromLTWH(-5.8, -7.4 + i * 0.85, 3.2, 0.85), Paint()..color = blend(color, pale, 0.2 * light.night));
    }
    // Its head looks about, and nods when it is pleased.
    canvas
      ..drawLine(const Offset(4.8, -8), const Offset(4.8, -12.6), arm..strokeWidth = 1.1)
      ..save()
      ..translate(4.8, -13)
      ..rotate(done != null ? math.sin(done * math.pi * 6) * 0.28 : 0.1 * wave(t, 8.6))
      ..drawRRect(RRect.fromLTRBR(-2.8, -2.6, 3.4, 1.2, const Radius.circular(1.3)), Paint()..color = pale);
    for (final x in const [-0.9, 1.7]) {
      canvas
        ..drawCircle(Offset(x, -0.8), 1.05, Paint()..color = const Color(0xFF17193A))
        ..drawCircle(Offset(x + 0.3, -1.1), 0.36, Paint()..color = const Color(0xFF9FE8FF));
    }
    canvas.restore();
    if (light.night > 0.05) glow(canvas, const Offset(8.4, -13.8), 5, const Color(0xFFCFF3FF), 0.7 * light.night);
    for (final x in const [-6.0, 0.0, 6.0]) {
      canvas
        ..save()
        ..translate(x, -2)
        ..rotate(gone / 2)
        ..drawCircle(Offset.zero, 2.1, Paint()..color = dark)
        ..drawCircle(Offset.zero, 1.05, Paint()..color = pale)
        ..drawLine(const Offset(0, -1.9), const Offset(0, 1.9), arm..strokeWidth = 0.6)
        ..drawLine(const Offset(-1.9, 0), const Offset(1.9, 0), arm)
        ..restore();
    }
  }

  void _surface(Canvas canvas, SceneLight light) {
    final hole = Paint()..color = light.land(0xFF1B153E, 0xFF62629F, warmth: 0.7).withValues(alpha: 0.75);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9 * u
      ..color = light.land(0xFF4A3F86, 0xFFC3C2EE, warmth: 0.7).withValues(alpha: 0.8);
    for (final c in _craters) {
      canvas
        ..drawOval(c, hole)
        ..drawArc(c.translate(0, 0.5 * u), 0.15, math.pi - 0.3, false, rim);
    }
  }

  /// The top of the mast beside the domes.
  late final _mast = Offset(_domes + 24 * u, _ground.at(_domes) - 14 * u);

  void _dome(Canvas canvas, SceneLight light) {
    final x = _domes, foot = _ground.at(x) + 3 * u;
    final wall = light.land(0xFF6A62A8, 0xFFE9EBFA, warmth: 0.7), dark = light.land(0xFF453C82, 0xFFB3B7DC, warmth: 0.7);
    final lamp = blend(light.land(0xFFFFD98A, 0xFF8FB9E6, warmth: 0), const Color(0xFFFFE3A0), light.night);
    // The dish on its mast.
    final mast = Paint()
      ..strokeWidth = 1.2 * u
      ..strokeCap = StrokeCap.round
      ..color = dark;
    final top = _mast;
    canvas
      ..drawLine(Offset(x + 24 * u, foot), top, mast)
      ..save()
      ..translate(top.dx, top.dy)
      ..rotate(-0.7)
      ..drawArc(Rect.fromCircle(center: Offset(0, -4.6 * u), radius: 5.4 * u), 0.35, math.pi - 0.7, true, Paint()..color = wall)
      ..drawLine(Offset(0, -1.4 * u), Offset(0, -6.6 * u), mast..strokeWidth = 0.8 * u)
      ..restore();
    canvas.drawCircle(top.translate(0, 0.5 * u), 1.1 * u, Paint()..color = dark);
    // Two domes, one behind the other.
    for (final (dx, r) in const [(-15.0, 9.0), (0.0, 14.0)]) {
      final c = Offset(x + dx * u, foot);
      canvas
        ..drawArc(Rect.fromCircle(center: c, radius: r * u), math.pi, math.pi, true, Paint()..color = wall)
        ..drawPath(
          Path()
            ..addArc(Rect.fromCircle(center: c, radius: r * u), -math.pi / 2.6, math.pi / 2.6)
            ..arcTo(Rect.fromCenter(center: c, width: r * 1.15 * u, height: r * 2 * u), 0, -math.pi / 2.35, false)
            ..close(),
          Paint()..color = dark.withValues(alpha: 0.55),
        );
    }
    final windows = Paint()..color = lamp;
    for (final (dx, dy, r) in const [(-7.0, 5.6, 1.7), (-1.5, 6.4, 1.9), (4.2, 5.6, 1.7), (-17.5, 3.9, 1.3), (-13.0, 4.2, 1.4)]) {
      final c = Offset(x + dx * u, foot - dy * u);
      glow(canvas, c, r * 3.4 * u, const Color(0xFFFFDD94), 0.55 * light.night);
      canvas.drawCircle(c, r * u, windows);
    }
  }

  void _rocket(Canvas canvas, SceneLight light) {
    final x = _x(0.61), foot = _ground.at(x) + 4 * u;
    final white = light.land(0xFF8C88C4, 0xFFFBFBFF, warmth: 0.7), grey = light.land(0xFF67609F, 0xFFC9CCE6, warmth: 0.7);
    final red = light.land(0xFF8A3F70, 0xFFF0625E, warmth: 0.4), dark = light.land(0xFF5E2B58, 0xFFC4454C, warmth: 0.4);
    canvas
      ..save()
      ..translate(x, foot)
      ..scale(u);
    Path body([double k = 1]) => Path()
      ..moveTo(0, -38)
      ..cubicTo(7 * k, -30, 8 * k, -17, 5.2 * k, -6)
      ..lineTo(-5.2, -6)
      ..cubicTo(-8, -17, -7, -30, 0, -38)
      ..close();
    canvas
      // Its feet.
      ..drawPath(
          Path()
            ..moveTo(5.4, -16)
            ..quadraticBezierTo(12.6, -10, 12, 0)
            ..quadraticBezierTo(9, -5, 4.4, -5.6)
            ..close(),
          Paint()..color = dark)
      ..drawPath(
          Path()
            ..moveTo(-5.4, -16)
            ..quadraticBezierTo(-12.6, -10, -12, 0)
            ..quadraticBezierTo(-9, -5, -4.4, -5.6)
            ..close(),
          Paint()..color = red)
      ..drawRRect(RRect.fromLTRBR(-3.4, -7, 3.4, -2.6, const Radius.circular(1)), Paint()..color = grey)
      ..drawPath(body(), Paint()..color = white)
      ..save()
      ..clipPath(body())
      ..drawRect(const Rect.fromLTRB(2, -38, 9, -4), Paint()..color = grey)
      ..drawPath(
          Path()
            ..moveTo(-8, -28.4)
            ..quadraticBezierTo(0, -25.6, 8, -28.4)
            ..lineTo(8, -40)
            ..lineTo(-8, -40)
            ..close(),
          Paint()..color = red)
      ..restore()
      ..drawCircle(const Offset(0, -18.6), 3.7, Paint()..color = dark)
      ..drawCircle(const Offset(0, -18.6), 2.6,
          Paint()..color = blend(light.land(0xFFFFDC8E, 0xFF8FD3F4, warmth: 0), const Color(0xFFFFE6A6), light.night))
      ..drawPath(
          Path()
            ..moveTo(0, -13)
            ..quadraticBezierTo(2.2, -7, 1.3, 0.6)
            ..lineTo(-1.3, 0.6)
            ..quadraticBezierTo(-2.2, -7, 0, -13)
            ..close(),
          Paint()..color = red);
    canvas.restore();
    glow(canvas, Offset(x, foot - 18.6 * u), 9 * u, const Color(0xFFFFE0A0), 0.4 * light.night);
  }
}
