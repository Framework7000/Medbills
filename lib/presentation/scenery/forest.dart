import 'dart:math' as math;
import 'dart:ui';

import 'art.dart';
import 'friends.dart';
import 'light.dart';

/// A forest clearing: two rows of trees in the haze, a chital by the pond, and
/// fireflies once it is dark.
class ForestArt extends SceneArt {
  ForestArt(super.spec) {
    final r = math.Random(12);
    // The far trees: one soft row, a little higher towards the sides.
    for (var x = -8 * u; x < w + 10 * u; x += (8 + r.nextDouble() * 8) * u) {
      final tall = (17 + r.nextDouble() * 13) * u * _side(x);
      final foot = _farGround.at(x) + 3 * u;
      r.nextDouble() < 0.62 ? _fir(_far, null, x, foot, tall) : _leafy(_far, null, null, x, foot + tall * 0.24, tall * 0.92);
    }
    // Bushes along their feet, so no light shows through under the crowns.
    for (var x = -4 * u; x < w + 6 * u; x += (3.6 + r.nextDouble() * 3) * u) {
      _far.addOval(Rect.fromCircle(center: Offset(x, _farGround.at(x)), radius: (3.6 + r.nextDouble() * 3.2) * u));
    }
    // The near ones, in small groups with gaps between them.
    var x = -6 * u;
    while (x < w + 12 * u) {
      final group = 1 + r.nextInt(3);
      for (var i = 0; i < group; i++) {
        final tall = (30 + r.nextDouble() * 19) * u * _side(x);
        final foot = _meadow.at(x) + (2 + r.nextDouble() * 3) * u;
        if (r.nextDouble() < 0.6) {
          _trunks.addRect(Rect.fromLTRB(x - 0.03 * tall, foot - 0.12 * tall, x + 0.03 * tall, foot));
          _fir(_near, _nearShade, x, foot - 0.03 * tall, tall);
          _tops.add(Offset(x, foot - tall * 1.02));
        } else {
          _leafy(_leaves, _leavesLit, _trunks, x, foot, tall * 0.86);
          _tops.add(Offset(x + tall * 0.03, foot - tall * 0.99));
        }
        x += (11 + r.nextDouble() * 10) * u;
      }
      x += (16 + r.nextDouble() * 54) * u;
    }
    for (var i = 0; i < 26; i++) {
      final gx = r.nextDouble() * w, gy = lerpDouble(horizon + 14 * u, h - 6 * u, r.nextDouble())!;
      if ((gx - _pond.center.dx).abs() < _pond.width * 0.7) continue;
      final s = (1.9 + r.nextDouble() * 1.5) * u;
      for (final (dx, dy) in const [(-0.75, 0.85), (0.0, 1.35), (0.7, 0.95)]) {
        _grass
          ..moveTo(gx + dx * s * 0.25, gy)
          ..quadraticBezierTo(gx + dx * s * 0.3, gy - dy * s * 0.6, gx + dx * s, gy - dy * s);
      }
    }
  }

  static const _top = (0xFF0A1A2D, 0xFF18244F, 0xFF35507F, 0xFF155A86, 0xFF0D5C80, 0xFF2C2C60);
  /// The sky where words stand: dark enough for white ones at any hour.
  static const words = (0xFF113240, 0xFF343A70, 0xFF75618F, 0xFF356B86, 0xFF1D7383, 0xFF874467);
  static const _low = (0xFF2B5F63, 0xFF8A6390, 0xFFFFCBA3, 0xFFFFE6B0, 0xFFC4EACB, 0xFFFFA768);

  late final _hills = Ridge(horizon - 9 * u, 8 * u, 330 * u, 1.3);
  late final _farGround = Ridge(horizon + 1 * u, 2.4 * u, 210 * u, 0.4);
  late final _meadow = Ridge(horizon + 8 * u, 3.4 * u, 290 * u, 2.1);
  late final _pond = Rect.fromCenter(
      center: Offset(lerpDouble(spec.sunLeft, spec.sunRight, 0.65)!, math.min(horizon + 25 * u, h - 9 * u)), width: 74 * u, height: 9.5 * u);

  final _far = Path(), _near = Path(), _nearShade = Path(), _trunks = Path();
  final _leaves = Path(), _leavesLit = Path(), _grass = Path();
  final _tops = <Offset>[];

  /// Trees stand taller towards the sides: the middle is the clearing.
  double _side(double x) => 0.74 + 0.42 * math.pow((x / w - 0.5).abs() * 2, 1.4);

  static void _fir(Path body, Path? shade, double x, double foot, double tall) {
    for (final (a, b, half) in const [(0.0, 0.42, 0.16), (0.21, 0.70, 0.235), (0.45, 0.97, 0.31)]) {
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
    }
  }

  static void _leafy(Path crown, Path? lit, Path? trunks, double x, double foot, double tall) {
    final a = tall * 0.27, c = Offset(x, foot - tall * 0.66);
    void round(Path p, double dx, double dy, double r) =>
        p.addOval(Rect.fromCircle(center: c + Offset(dx * a, dy * a), radius: r * a));
    if (trunks == null) {
      crown.addRect(Rect.fromLTRB(x - 0.035 * tall, foot - tall * 0.5, x + 0.035 * tall, foot));
    } else {
      trunks.addRect(Rect.fromLTRB(x - 0.032 * tall, foot - tall * 0.5, x + 0.032 * tall, foot));
    }
    round(crown, 0, 0.1, 1);
    round(crown, -0.82, 0.42, 0.72);
    round(crown, 0.86, 0.38, 0.7);
    round(crown, 0.12, -0.62, 0.72);
    if (lit != null) {
      round(lit, -0.34, -0.2, 0.62);
      round(lit, -0.92, 0.3, 0.42);
      round(lit, -0.06, -0.78, 0.42);
    }
  }

  @override
  void behind(Canvas canvas, SceneLight light) {
    sky(canvas, light, _top, words, _low);
    stars(canvas, light.night);
    sunAndMoon(canvas, light);
  }

  @override
  void drift(Canvas canvas, SceneLight light, double t) {
    clouds(canvas, light, t, blend(const Color(0xFF4E8A92), const Color(0xFFFFFFFF), light.day));
    birds(canvas, light, t);
  }

  @override
  void land(Canvas canvas, SceneLight light) {
    final haze = light.tint(_low);
    final farGreen = light.land(0xFF24585A, 0xFF8FCDA4);
    under(canvas, _hills, blend(farGreen, haze, 0.55), blend(farGreen, haze, 0.15));

    final far = light.land(0xFF1D4A4D, 0xFF66B08C);
    canvas.drawPath(_far, Paint()..color = far);
    under(canvas, _farGround, far, light.land(0xFF17403F, 0xFF4C9A6D));

    // Mist between the two rows, thickest early in the morning.
    final mist = 0.10 + 0.22 * light.warm;
    canvas.drawRect(
      Rect.fromLTWH(0, horizon - 22 * u, w, 42 * u),
      Paint()
        ..shader = Gradient.linear(Offset(0, horizon - 22 * u), Offset(0, horizon + 8 * u),
            [haze.withValues(alpha: 0), haze.withValues(alpha: mist)]),
    );

    under(canvas, _meadow, light.land(0xFF1E4E39, 0xFF5FAA54), light.land(0xFF0F2C22, 0xFF2E7743));
    _water(canvas, light);
    canvas.drawPath(_trunks, Paint()..color = light.land(0xFF1C2226, 0xFF5F4636));
    canvas.drawPath(_leaves, Paint()..color = light.land(0xFF14433A, 0xFF2C8550));
    canvas.drawPath(_leavesLit, Paint()..color = light.land(0xFF1C5444, 0xFF4BA35F));
    canvas.drawPath(_near, Paint()..color = light.land(0xFF174A3C, 0xFF2F8A5B));
    canvas.drawPath(_nearShade, Paint()..color = light.land(0xFF10362F, 0xFF1F6B49));
    if (!calm && u > 0.62) {
      canvas.drawPath(
        _grass,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * u
          ..strokeCap = StrokeCap.round
          ..color = light.land(0xFF2A6B4B, 0xFF84CC70).withValues(alpha: 0.75),
      );
    }
  }

  @override
  void alive(Canvas canvas, SceneLight light, double t, Friends? friends) {
    _shimmer(canvas, t);
    if (!calm) _chital(canvas, light, t, friends?.look);
    _fireflies(canvas, light, t);
  }

  @override
  late final List<Offset> high = () {
    final seen = [for (final p in _tops) if (p.dx > spec.sunLeft - 12 * u && p.dx < spec.sunRight + 12 * u) p];
    return seen.isEmpty ? [Offset(w / 2, horizon)] : seen;
  }();

  @override
  late final List<Offset> low = [
    for (final (x, y) in const [(0.1, 0.1), (0.3, 0.75), (0.52, 0.4), (0.74, 0.9), (0.9, 0.3)])
      Offset(lerpDouble(spec.sunLeft, spec.sunRight, x)!, lerpDouble(horizon + 33 * u, h - 6 * u, y)!),
  ]..sort((a, b) => a.dy.compareTo(b.dy));

  @override
  void company(Canvas canvas, SceneLight light, double t, Friends friends) {
    final hare = friends.ground;
    final on = hare.live(t, low, pace: 27 * u, stay: 8);
    // It goes in hops of about its own length.
    final hops = math.max(1, (hare.length / (13 * u)).round());
    final hop = hare.moves(t) ? (hare.way(t) * hops) % 1.0 : 0.0;
    final glad = hare.pleased(t);
    final jump = glad == null ? 0.0 : math.sin(math.pi * ((glad * 3) % 1.0)).abs() * (glad < 0.67 ? 1 : 0);
    final near = lerpDouble(0.86, 1.12, ((on.dy - horizon) / (h - horizon)).clamp(0.0, 1.0))!;
    canvas.drawOval(Rect.fromCenter(center: on, width: 13 * u * near, height: 2.6 * u * near),
        Paint()..color = const Color(0xFF0B2A1C).withValues(alpha: 0.22));
    stand(canvas, on - Offset(0, (math.sin(math.pi * hop) * 4.2 + jump * 4.6) * u), u * near, hare.right,
        () => _hare(canvas, light, t, math.sin(math.pi * hop)),
        turn: hare.moves(t) ? -0.16 * math.cos(math.pi * hop) : 0);
    hearts(canvas, on - Offset(0, 13 * u), glad);

    final bird = friends.air;
    final at = bird.live(t, high, pace: 66 * u, stay: 11, bend: 0.12, below: open);
    final flying = bird.moves(t) || !high.any((p) => (p - at).distance < 1);
    if (flying) {
      stand(canvas, at - Offset(0, 4 * u), u * 0.94, bird.right, () => _flying(canvas, light, t, bird.moves(t) ? 1 : 0.4));
    } else {
      stand(canvas, at + Offset(0, 0.6 * u), u * 0.94, bird.right, () => _perched(canvas, light, t));
    }
    hearts(canvas, at - Offset(0, 11 * u), bird.pleased(t));
  }

  /// A brown hare, about 13 long. [up] is how far it is off the ground.
  void _hare(Canvas canvas, SceneLight light, double t, double up) {
    final coat = Paint()..color = light.land(0xFF6B5A66, 0xFFD8AE80);
    final dark = Paint()..color = light.land(0xFF54465A, 0xFFB98A5C);
    final pale = Paint()..color = light.land(0xFF9A90A6, 0xFFFFF6E8);
    final ear = 0.10 * wave(t, 3.7) * wave(t, 11, 1);
    void leg(double x, double y, double long, double turn, Paint paint) => canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn)
      ..drawRRect(RRect.fromLTRBR(-0.75, 0, 0.75, long, const Radius.circular(0.7)), paint)
      ..restore();
    leg(2.6, -3.0, 3.0, -0.5 * up, dark);
    canvas.drawCircle(const Offset(-6.6, -4.4), 1.55, pale);
    canvas.drawOval(const Rect.fromLTRB(-6.6, -7.6, 3.6, -0.7), coat);
    leg(3.4, -3.2, 3.2, -0.7 * up, coat);
    canvas
      ..drawCircle(const Offset(-3.4, -3.3), 2.9, coat)
      ..save()
      ..translate(-3.6, -1)
      ..rotate(0.75 * up)
      ..drawOval(const Rect.fromLTRB(-2.9, -0.5, 2.7, 1), dark)
      ..restore();
    for (final (turn, paint) in [(-0.62 + ear, dark), (-0.3 - ear, coat)]) {
      canvas
        ..save()
        ..translate(3.2, -8.4)
        ..rotate(turn)
        ..drawOval(const Rect.fromLTRB(-0.95, -7, 0.95, 0.8), paint)
        ..restore();
    }
    canvas
      ..drawOval(const Rect.fromLTRB(1.4, -9.8, 7, -4.8), coat)
      ..drawOval(const Rect.fromLTRB(-1.6, -2.6, 2.8, -0.9), pale)
      ..drawCircle(const Offset(4.9, -7.9), 0.62, Paint()..color = const Color(0xFF2A1C1A))
      ..drawCircle(const Offset(5.1, -8.1), 0.2, Paint()..color = const Color(0xFFFFFFFF))
      ..drawCircle(const Offset(6.9, -7.0), 0.42, Paint()..color = light.land(0xFF8A5A70, 0xFFE58B8B));
  }

  (Paint, Paint, Paint) _feathers(SceneLight light) => (
        Paint()..color = light.land(0xFFB4BEDC, 0xFFFFFFFF, warmth: 0.6),
        Paint()..color = light.land(0xFF8C97BC, 0xFFDDE6EE, warmth: 0.6),
        Paint()..color = light.land(0xFF10162E, 0xFF1D2740, warmth: 0.3),
      );

  /// Its two long tail feathers, from [from] on, about 20 long.
  void _train(Canvas canvas, SceneLight light, double t, Offset from, Offset way) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.85
      ..color = light.land(0xFFB4BEDC, 0xFFFFFFFF, warmth: 0.6);
    for (final (i, spread) in const [0.55, -0.55].indexed) {
      // Side by side at first, then a little apart, both swaying as one.
      final sway = wave(t, 3.1) * 1.6, aside = Offset(-way.dy, way.dx);
      Offset point(double long, double off) => from + way * long + aside * off;
      final a = point(7, spread * 1.6 - sway * 0.5), b = point(14, spread * 2.6 + sway * 0.9), c = point(21.0 - i * 3.2, spread * 5.2 + sway * 1.7);
      canvas.drawPath(Path()..moveTo(from.dx, from.dy)..cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy), line);
    }
  }

  void _head(Canvas canvas, Paint black, Offset at) {
    canvas
      ..drawPath(
          Path()
            ..moveTo(at.dx + 1.4, at.dy - 2.1)
            ..quadraticBezierTo(at.dx - 1.6, at.dy - 3.4, at.dx - 4.4, at.dy - 3.5)
            ..quadraticBezierTo(at.dx - 2.8, at.dy - 1.6, at.dx - 1.8, at.dy + 0.4)
            ..close(),
          black)
      ..drawCircle(at, 2.45, black)
      ..drawPath(
          Path()
            ..moveTo(at.dx + 2, at.dy - 0.9)
            ..lineTo(at.dx + 5, at.dy + 0.3)
            ..lineTo(at.dx + 2, at.dy + 1)
            ..close(),
          Paint()..color = const Color(0xFF6C93B4))
      ..drawCircle(at + const Offset(0.9, -0.4), 0.95, Paint()..color = const Color(0xFF7CC4EA))
      ..drawCircle(at + const Offset(0.95, -0.4), 0.5, Paint()..color = const Color(0xFF0C1222));
  }

  /// The paradise flycatcher of these forests, "doodhraj", sitting.
  void _perched(Canvas canvas, SceneLight light, double t) {
    final (white, grey, black) = _feathers(light);
    final nod = wave(t, 5.3) > 0.86 ? 0.5 : 0.0;
    _train(canvas, light, t, const Offset(-3.6, -3), const Offset(-0.52, 0.85));
    final leg = Paint()
      ..strokeWidth = 0.6
      ..color = const Color(0xFF55627A);
    canvas
      ..drawLine(const Offset(-0.4, -2.4), const Offset(-0.2, 0), leg)
      ..drawLine(const Offset(0.9, -2.6), const Offset(1.2, 0), leg)
      ..save()
      ..translate(-0.4, -5.4)
      ..rotate(-0.72)
      ..drawOval(const Rect.fromLTRB(-5.2, -2.9, 5, 2.9), white)
      ..drawOval(const Rect.fromLTRB(-5.6, -1.7, 2.4, 1.3), grey)
      ..restore();
    _head(canvas, black, Offset(3.2, -10.2 + nod));
  }

  /// The same bird on the wing; [hurry] is how strongly it beats.
  void _flying(Canvas canvas, SceneLight light, double t, double hurry) {
    final (white, grey, black) = _feathers(light);
    final beat = math.sin(t * 2 * math.pi * (1.7 + 1.5 * hurry));
    Path wing(double lift, double back) => Path()
      ..moveTo(2.6, -1)
      ..quadraticBezierTo(1.4 - back, -6 * lift - 1, -3 - back, -10.5 * lift)
      ..quadraticBezierTo(-5 - back, -4.5 * lift, -3, -0.4)
      ..close();
    canvas.drawPath(wing(beat * 0.9 + 0.12, 1.4), grey);
    _train(canvas, light, t, const Offset(-4.6, 0.2), const Offset(-0.98, 0.17));
    canvas
      ..save()
      ..rotate(-0.12)
      ..drawOval(const Rect.fromLTRB(-5.4, -2.4, 4.8, 2.4), white)
      ..restore()
      ..drawPath(wing(beat + 0.05, 0), white);
    _head(canvas, black, const Offset(5.6, -2));
  }

  /// The spotted deer of these forests, about 30 tall. It stands still and
  /// only looks around now and then.
  void _chital(Canvas canvas, SceneLight light, double t, [Offset? look]) {
    final coat = Paint()..color = light.land(0xFF5A4452, 0xFFC9824A);
    final dark = Paint()..color = light.land(0xFF43333F, 0xFFA5653A);
    final pale = Paint()..color = light.land(0xFF8A7C8C, 0xFFFFF1DC);
    canvas
      ..save()
      ..translate(_pond.left - 13 * u, _pond.center.dy + 2 * u)
      ..scale(u * 0.98);
    void leg(double x, double foot, Paint paint) => canvas.drawPath(
          Path()
            ..moveTo(x - 1.3, -10)
            ..lineTo(x + 1.3, -10)
            ..lineTo(foot + 0.55, 0)
            ..lineTo(foot - 0.55, 0)
            ..close(),
          paint,
        );
    leg(-5.4, -4.6, dark);
    leg(4.6, 5.2, dark);
    leg(-7.4, -7.9, coat);
    leg(6.6, 6.9, coat);
    canvas
      ..drawPath(
          Path()
            ..moveTo(-9.6, -13.6)
            ..cubicTo(-9.4, -17.4, -3.6, -17, 0.4, -16.2)
            ..cubicTo(4, -15.6, 7, -17, 9.2, -18.4)
            ..cubicTo(10.4, -13.6, 9, -9.4, 6.2, -8.6)
            ..cubicTo(2, -7.8, -3, -8.4, -6, -8.4)
            ..cubicTo(-9, -8.6, -10, -11, -9.6, -13.6)
            ..close(),
          coat)
      ..drawPath(
          Path()
            ..moveTo(-9.2, -14.8)
            ..quadraticBezierTo(-11.8, -13.6, -11.2, -9.8)
            ..quadraticBezierTo(-9.6, -11, -8.8, -12.4)
            ..close(),
          pale);
    for (final (x, y) in const [(-7.0, -14.2), (-4.4, -15.0), (-1.6, -14.5), (1.2, -14.4), (-5.6, -12.2), (-2.8, -12.4), (0.2, -12.0), (3.2, -13.2)]) {
      canvas.drawCircle(Offset(x, y), 0.62, pale);
    }
    // Neck, head and antlers turn a little as it looks around.
    canvas
      ..translate(7.2, -15.4)
      ..rotate(look == null
          ? 0.09 * wave(t, 17) + 0.05 * wave(t, 7.3, 1)
          : ((look.dy - (_pond.center.dy - 24 * u)) / (260 * u)).clamp(-0.26, 0.2) + 0.02 * wave(t, 7.3, 1))
      ..translate(-7.2, 15.4);
    final antler = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.95
      ..color = light.land(0xFF6F6270, 0xFF8A6A4A);
    canvas
      ..drawPath(
          Path()
            ..moveTo(11.2, -26)
            ..cubicTo(8.2, -28.6, 7.6, -32, 9.8, -35.2)
            ..moveTo(9, -29.4)
            ..quadraticBezierTo(11.2, -30.2, 11.8, -32.4)
            ..moveTo(12, -26.2)
            ..cubicTo(11.6, -29.4, 13, -32.6, 15.6, -34.4)
            ..moveTo(12.2, -29.6)
            ..quadraticBezierTo(14.4, -29.6, 15.6, -31),
          antler)
      ..drawPath(
          Path()
            ..moveTo(4.6, -16.6)
            ..cubicTo(7.6, -18.4, 8.8, -22, 9.4, -25.4)
            ..quadraticBezierTo(12.4, -27.6, 14, -25.2)
            ..quadraticBezierTo(16.4, -24, 17.8, -22.4)
            ..quadraticBezierTo(17.4, -21, 14.6, -21.2)
            ..quadraticBezierTo(13, -21, 12.4, -20)
            ..cubicTo(11.4, -17, 10.4, -14.4, 8, -12)
            ..close(),
          coat)
      ..drawPath(
          Path()
            ..moveTo(10, -25.4)
            ..quadraticBezierTo(6.6, -26.8, 5.4, -25)
            ..quadraticBezierTo(7.6, -23.4, 10, -24)
            ..close(),
          dark)
      ..drawCircle(const Offset(13.2, -24), 0.55, Paint()..color = const Color(0xFF2B1D18))
      ..drawCircle(const Offset(17.4, -22.3), 0.6, Paint()..color = const Color(0xFF3A2A26))
      ..restore();
  }

  void _water(Canvas canvas, SceneLight light) {
    if (h - horizon < 22 * u) return;
    canvas.drawOval(_pond.inflate(1.6 * u), Paint()..color = light.land(0xFF17402F, 0xFF3F8C4B));
    canvas.drawOval(
      _pond,
      Paint()
        ..shader = Gradient.linear(_pond.topCenter, _pond.bottomCenter,
            [blend(light.tint(_low), light.tint(words), 0.25), light.tint(words)]),
    );
  }

  /// Light on the pond, coming and going.
  void _shimmer(Canvas canvas, double t) {
    if (h - horizon < 22 * u) return;
    final glint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1 * u
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.45);
    for (final (dx, dy, l) in const [(-0.2, -0.12, 0.2), (0.12, 0.16, 0.26), (-0.05, 0.3, 0.12)]) {
      final x = _pond.center.dx + dx * _pond.width + wave(t, 9, dx * 9) * 1.6 * u;
      final y = _pond.center.dy + dy * _pond.height;
      canvas.drawLine(Offset(x, y), Offset(x + l * _pond.width, y), glint);
    }
  }

  static final _flies = () {
    final r = math.Random(5);
    return [for (var i = 0; i < 15; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble() * math.pi * 2)];
  }();

  void _fireflies(Canvas canvas, SceneLight light, double t) {
    if (light.night < 0.35 || calm) return;
    for (final (i, (x, y, phase)) in _flies.indexed) {
      final pulse = math.pow(math.max(0, wave(t, 5.5 + i % 4, phase)), 1.6) * light.night;
      if (pulse < 0.03) continue;
      final at = Offset(
        x * w + wave(t, 23 + i % 7, phase) * 9 * u,
        lerpDouble(horizon - 12 * u, h - 8 * u, y)! + wave(t, 17 + i % 5, phase * 2) * 5 * u,
      );
      glow(canvas, at, 6.5 * u, const Color(0xFFDCF58A), 0.5 * pulse);
      canvas.drawCircle(at, 1.15 * u, Paint()..color = const Color(0xFFF4FFC2).withValues(alpha: pulse));
    }
  }
}
