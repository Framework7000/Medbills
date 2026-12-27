import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show protected;

import 'friends.dart';
import 'light.dart';

/// Where a scene is drawn.
class SceneSpec {
  const SceneSpec({
    required this.size,
    required this.horizon,
    required this.sunLeft,
    required this.sunRight,
    required this.sunTop,
    this.clear = 0,
    this.unit,
    this.calm = false,
  });

  final Size size;

  /// Where land or water begins.
  final double horizon;

  /// The sun's way: it rises at [sunLeft] on the horizon, stands at [sunTop]
  /// at noon and sets at [sunRight].
  final double sunLeft;
  final double sunRight;
  final double sunTop;

  /// Down to here words may stand in the sky: it stays dark enough for them,
  /// and what flies keeps below.
  final double clear;

  /// How big things are drawn; by itself it follows from the size.
  final double? unit;

  /// Words stand all over this picture: nothing bright in it, and of the sun
  /// only its glow.
  final bool calm;

  /// A picture to look at: in a window, or over a page with room for it.
  factory SceneSpec.picture(Size size) => SceneSpec(
        size: size,
        horizon: size.height * 0.68,
        sunLeft: size.width * 0.1,
        sunRight: size.width * 0.9,
        sunTop: size.height * 0.2,
      );

  /// Behind a whole page: its title and words stand in the sky, down to
  /// [words], and the land lies along the bottom. Only [left] to [right] of
  /// it stays open. The sun keeps below whatever lies over the sky.
  factory SceneSpec.page(Size size, {double left = 0, double? right, double words = 0}) {
    final open = math.max(1.0, (right ?? size.width) - left);
    final u = math.min(size.height / 300, open / 206).clamp(0.9, 3.0);
    final horizon = math.max(size.height - 50 * u, size.height * 0.5);
    return SceneSpec(
      size: size,
      horizon: horizon,
      sunLeft: left + open * 0.09,
      sunRight: left + open * 0.91,
      sunTop: 0,
      clear: words,
      unit: u,
    );
  }

  /// The slim bar over a page on a computer. The title stands at its left
  /// and the buttons at its right; the sun goes between them.
  factory SceneSpec.bar(Size size) => SceneSpec(
        size: size,
        horizon: size.height * 0.74,
        sunLeft: math.min(330, size.width * 0.34),
        sunRight: math.max(size.width - 620, size.width * 0.54),
        sunTop: size.height * 0.3,
      );

  /// The bar over a page on a phone, where words and buttons take it all:
  /// the land keeps below them.
  factory SceneSpec.phoneBar(Size size) => SceneSpec(
        size: size,
        horizon: size.height - 19,
        sunLeft: size.width * 0.12,
        sunRight: size.width * 0.88,
        sunTop: size.height * 0.28,
        unit: 0.43,
        calm: true,
      );

  @override
  bool operator ==(Object other) =>
      other is SceneSpec &&
      other.size == size &&
      other.horizon == horizon &&
      other.sunLeft == sunLeft &&
      other.sunRight == sunRight &&
      other.sunTop == sunTop &&
      other.clear == clear &&
      other.unit == unit &&
      other.calm == calm;

  @override
  int get hashCode => Object.hash(size, horizon, sunLeft, sunRight, sunTop, clear, unit, calm);
}

/// From colour to colour, down [area] or [across] it, each of [steps] at its
/// height (or from its left). Beyond the last one it stays as it is.
///
/// Every pair of colours is drawn by itself. One gradient over three colours
/// leaves a stray line on some phones, just where a pair ends and the next one
/// begins (seen on Android, 27 Dec 2026; `speed/seams.dart` looks for it).
void paintSteps(Canvas canvas, Rect area, List<(double, Color)> steps, {bool across = false}) {
  final at = [for (final (p, _) in steps) wholePixel(canvas, p, across: across)];
  final end = across ? area.right : area.bottom;
  void part(double from, double to, Color first, Color last) {
    if (to <= from) return;
    // With hard edges: each pixel belongs to one part, none lies between two.
    final paint = Paint()..isAntiAlias = false;
    if (first == last) {
      paint.color = last;
    } else {
      paint.shader = across
          ? Gradient.linear(Offset(from, 0), Offset(to, 0), [first, last])
          : Gradient.linear(Offset(0, from), Offset(0, to), [first, last]);
    }
    canvas.drawRect(
        across ? Rect.fromLTRB(from, area.top, to, area.bottom) : Rect.fromLTRB(area.left, from, area.right, to), paint);
  }

  // Should an edge be soft all the same, its own colour lies under it.
  if (steps.every((s) => s.$2.a == 1)) canvas.drawRect(area, Paint()..color = steps[steps.length ~/ 2].$2);
  for (var i = 1; i < steps.length; i++) {
    part(at[i - 1], at[i], steps[i - 1].$2, steps[i].$2);
  }
  part(at.last, end, steps.last.$2, steps.last.$2);
}

/// [p] moved to the nearest edge between two pixels of [canvas].
double wholePixel(Canvas canvas, double p, {bool across = false}) {
  final m = canvas.getTransform(), scale = m[across ? 0 : 5], shift = m[across ? 12 : 13];
  return scale == 0 ? p : ((p * scale + shift).roundToDouble() - shift) / scale;
}

/// Something large and soft that sways and breathes: it is printed once, and
/// then only put a little further on and a little brighter or paler.
class Veil {
  const Veil(this.name, this.area, this.draw, this.at);
  final String name;

  /// The part of the picture it takes up.
  final Rect area;
  final void Function(Canvas canvas) draw;

  /// How far it has swayed at a moment (across, down), and how clearly it
  /// shows.
  final (double, double, double) Function(double t) at;
}

/// Something that hangs in the sky, drawn around its middle. It glides down
/// when a bill grows over the place where it hung.
class Hung {
  const Hung(this.name, this.reach, this.at, this.draw);
  final String name;

  /// How far it goes from its middle, its light included.
  final double reach;
  final Offset Function() at;
  final void Function(Canvas canvas) draw;
}

/// One place, drawn for one size. Shapes that never change are made once in
/// the constructor.
///
/// It is drawn in layers. What stands still ([behind], [land]) is printed
/// once and put on the screen as a photo, and so are the large soft things
/// that only sway or breathe ([veils]) and those that hang in the sky
/// ([hung]): they are moved about as they are. Only what is small and moves
/// by itself ([drift], [alive], [company]) is drawn again.
abstract class SceneArt {
  SceneArt(this.spec)
      : w = spec.size.width,
        h = spec.size.height,
        u = spec.unit ?? math.min(spec.size.height / 130, spec.size.width / 250).clamp(0.5, 3.2);

  final SceneSpec spec;
  final double w;
  final double h;

  /// The size things are drawn at: about 0.5 in a slim bar, 1.5 in a picture.
  final double u;

  double get horizon => spec.horizon;
  bool get calm => spec.calm;

  /// Down to here something lies over the sky just now: the words that stand
  /// in it, or a bill that grows. All that hangs and flies keeps below it.
  double get covered => math.max(_covered, spec.clear);
  double _covered = 0;
  set covered(double down) => _covered = spec.clear == 0 ? 0 : down;

  /// A height in the open sky: 0 under what lies over it (or at the top), 1
  /// on the horizon.
  double up(double p) => _up(p, covered);
  double _up(double p, double covered) => lerpDouble(math.min(covered, horizon * 0.72), horizon, p)!;

  /// The same with nothing over the sky but the words: for prints, which must
  /// not be made anew while a bill grows.
  @protected
  double bare(double p) => _up(p, spec.clear);

  /// How much lower things hang just now than they would there.
  @protected
  double sunk(double p) => up(p) - bare(p);

  /// The whole picture in the light of the moment, as it is at [t] seconds,
  /// with the [friends] that live in it.
  void paint(Canvas canvas, SceneLight light, double t, {Friends? friends}) {
    behind(canvas, light);
    for (final v in veils(light)) {
      final (dx, dy, shown) = v.at(t);
      canvas
        ..saveLayer(v.area.translate(dx, dy), Paint()..color = Color.fromRGBO(0, 0, 0, shown))
        ..translate(dx, dy);
      v.draw(canvas);
      canvas.restore();
    }
    twinkle(canvas, light, t);
    for (final thing in hung(light)) {
      final at = thing.at();
      canvas
        ..save()
        ..translate(at.dx, at.dy);
      thing.draw(canvas);
      canvas.restore();
    }
    drift(canvas, light, t);
    land(canvas, light);
    alive(canvas, light, t, friends);
    if (friends != null) company(canvas, light, t, friends);
  }

  /// The sky (or the water) and all that stands still in it.
  void behind(Canvas canvas, SceneLight light);

  /// Large, soft things in it that sway and breathe: a northern light, the
  /// beams of the sun under water.
  List<Veil> veils(SceneLight light) => const [];

  /// The stars that twinkle.
  void twinkle(Canvas canvas, SceneLight light, double t) => twinkling(canvas, light.night, t);

  /// The sun, the moon and whatever else hangs in the sky.
  List<Hung> hung(SceneLight light) => [?orb(light)];

  /// What goes by before the sky, behind the land.
  void drift(Canvas canvas, SceneLight light, double t);

  /// The land, none of it above [landTop].
  void land(Canvas canvas, SceneLight light);
  double get landTop => math.max(0, horizon - 75 * u);

  /// What moves on the land and before it.
  void alive(Canvas canvas, SceneLight light, double t, Friends? friends);

  /// Tells [friends] where they may go, and answers those who called them.
  void meet(Friends friends, double t) => friends.meet(
        t,
        onGround: (at) => at.dy > floor,
        within: (at, ground) => Offset(
          at.dx.clamp(spec.sunLeft - 10 * u, spec.sunRight + 10 * u),
          ground ? at.dy.clamp(low.first.dy, h - 6 * u) : at.dy.clamp(math.min(covered + 12 * u, floor - 1), floor),
        ),
        peekAt: Offset(lerpDouble(spec.sunLeft, spec.sunRight, 0.22)!, math.min(covered + 20 * u, floor)),
      );

  // ── Company ─────────────────────────────────────────────────────────────

  /// Where the one that flies (or swims) may rest, and the one on the ground.
  @protected
  List<Offset> get high;
  @protected
  List<Offset> get low;

  /// The sky is open from here on down.
  @protected
  double get open => covered + 6 * u;

  /// Above it the one in the air is at home, below it the one on the ground.
  @protected
  double get floor => horizon + 15 * u;

  /// Lets the friends go about and draws them.
  void company(Canvas canvas, SceneLight light, double t, Friends friends);

  /// A place on the canvas for one of them, looking its way.
  @protected
  void stand(Canvas canvas, Offset at, double size, bool right, void Function() draw, {double turn = 0}) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(right ? size : -size, size)
      ..rotate(turn);
    draw();
    canvas.restore();
  }

  /// Small hearts going up from one that is pleased; [p] goes from 0 to 1.
  @protected
  void hearts(Canvas canvas, Offset at, double? p) {
    if (p == null) return;
    for (final (i, (dx, size)) in const [(-5.0, 1.0), (4.5, 0.72), (-0.5, 1.2)].indexed) {
      final q = (p * 1.5 - i * 0.22).clamp(0.0, 1.0);
      if (q <= 0 || q >= 1) continue;
      final s = size * u * (0.6 + 0.4 * math.min(1, q * 4));
      final c = at + Offset((dx + math.sin(q * 7 + i * 2) * 1.6) * u, -(4 + q * 17) * u);
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy + 2.7 * s)
          ..cubicTo(c.dx - 5 * s, c.dy - 0.8 * s, c.dx - 2.3 * s, c.dy - 3.9 * s, c.dx, c.dy - 1.3 * s)
          ..cubicTo(c.dx + 2.3 * s, c.dy - 3.9 * s, c.dx + 5 * s, c.dy - 0.8 * s, c.dx, c.dy + 2.7 * s)
          ..close(),
        Paint()..color = const Color(0xFFFF6F86).withValues(alpha: math.min(1, (1 - q) * 2.2)),
      );
    }
  }

  // ── Sky ─────────────────────────────────────────────────────────────────

  void sky(Canvas canvas, SceneLight light, Tints top, Tints words, Tints low, {double? bottom}) {
    final end = bottom ?? horizon;
    // The pale part stays low, under the words.
    final middle = calm ? 0.9 : math.max(0.56, math.min(0.8, spec.clear / end));
    final a = light.tint(top), b = light.tint(words), c = light.tint(low);
    // One pair of colours passes into the next in a bend, not at a corner:
    // that would be seen as a line across the sky.
    final bend = math.min(0.14, (1 - middle) * 0.9);
    final from = Color.lerp(a, b, 1 - bend / middle)!, to = Color.lerp(b, c, bend / (1 - middle))!;
    const n = 7;
    paintSteps(canvas, Rect.fromLTWH(0, 0, w, h), [
      (0, a),
      for (var i = 0; i <= n; i++)
        ((middle + bend * (2 * i / n - 1)) * end, Color.lerp(Color.lerp(from, b, i / n), Color.lerp(b, to, i / n), i / n)!),
      (end, c),
    ]);
  }

  /// Where the sun (or, by night, the moon) stands.
  Offset at(double along) {
    final top = covered > 0 ? math.min(covered + 23 * u, horizon - 14 * u) : spec.sunTop;
    return Offset(
      lerpDouble(spec.sunLeft, spec.sunRight, along)!,
      horizon + 6 * u - math.sin(math.pi * along) * (horizon + 6 * u - top),
    );
  }

  Offset? sunNow(SceneLight light) => light.sky.sunAt == null ? null : at(light.sky.sunAt!);
  Offset? moonNow(SceneLight light) => light.sky.moonAt == null ? null : at(light.sky.moonAt!);

  void glow(Canvas canvas, Offset at, double radius, Color color, double strength) {
    if (strength <= 0.005) return;
    // A wide faint one and a small one over it, each of two colours only (see
    // [paintSteps]): together it falls to 0.36 of its strength at 0.42 of the
    // way, and then slowly to nothing.
    final wide = strength * 0.36 / 0.58;
    for (final (r, a) in [(radius, wide), (radius * 0.42, (strength - wide) / (1 - wide))]) {
      canvas.drawCircle(
          at, r, Paint()..shader = Gradient.radial(at, r, [color.withValues(alpha: a), color.withValues(alpha: 0)]));
    }
  }

  /// The sun or the moon, with the light around it.
  @protected
  Hung? orb(SceneLight light) {
    final r = 10.5 * u;
    if (light.sky.sunAt case final along?) {
      return Hung('sun', r * 5, () => at(along), (canvas) {
        final low = light.warm;
        glow(canvas, Offset.zero, r * (calm ? 5 : 4.2), blend(const Color(0xFFFFF1BE), const Color(0xFFFFB07C), low), calm ? 0.26 : 0.6);
        if (calm) return;
        canvas.drawCircle(Offset.zero, r, Paint()..color = blend(const Color(0xFFFFE88F), const Color(0xFFFFBE6E), low));
        canvas.drawCircle(Offset.zero, r * 0.82, Paint()..color = blend(const Color(0xFFFFF0AE), const Color(0xFFFFCD86), low));
      });
    }
    final along = light.sky.moonAt;
    if (along == null || light.night <= 0) return null;
    return Hung('moon', r * 3.6, () => at(along), (canvas) {
      glow(canvas, Offset.zero, r * 3.6, const Color(0xFFBFD3FF), (calm ? 0.12 : 0.3) * light.night);
      if (!calm) _moon(canvas, Offset.zero, r * 0.86, light.sky.moonPhase, light.night);
    });
  }

  void _moon(Canvas canvas, Offset at, double r, double phase, double shown) {
    // Never quite gone, so the night has its moon.
    final p = phase.clamp(0.08, 0.92);
    canvas.drawCircle(at, r, Paint()..color = const Color(0xFFDCE6FF).withValues(alpha: 0.13 * shown));
    final waxing = p < 0.5;
    final k = math.cos(2 * math.pi * p); // 1 new … −1 full
    final path = Path()..moveTo(at.dx, at.dy - r);
    path.arcToPoint(Offset(at.dx, at.dy + r), radius: Radius.circular(r), clockwise: waxing);
    path.arcToPoint(
      Offset(at.dx, at.dy - r),
      radius: Radius.elliptical(math.max(k.abs() * r, 0.01), r),
      clockwise: waxing ? k < 0 : k > 0,
    );
    canvas.drawPath(path..close(), Paint()..color = const Color(0xFFFFF6DC).withValues(alpha: shown));
  }

  late final List<(Offset, double, double)> _stars = () {
    final r = math.Random(7);
    final count = math.max(w / 13, w * horizon / 5200).round().clamp(18, spec.clear > 0 ? 170 : 90);
    return [
      for (var i = 0; i < count; i++)
        (
          Offset(r.nextDouble() * w, math.pow(r.nextDouble(), 1.25) * horizon * 0.86),
          (0.45 + r.nextDouble() * r.nextDouble() * 1.15) * math.max(u, 0.7),
          r.nextDouble() * math.pi * 2,
        ),
    ];
  }();

  /// The stars that stand still. Every third one twinkles ([twinkle]).
  void stars(Canvas canvas, double shown) => _dots(canvas, shown, (i, _) => i % 3 == 0 ? 0 : 0.8);

  /// The others, each in its own time.
  @protected
  void twinkling(Canvas canvas, double shown, double t) =>
      _dots(canvas, shown, (i, phase) => i % 3 == 0 ? 0.55 + 0.45 * math.sin(t * 0.9 + phase) : 0);

  void _dots(Canvas canvas, double shown, double Function(int i, double phase) bright) {
    if (shown <= 0.02) return;
    final paint = Paint();
    for (final (i, (at, r, phase)) in _stars.indexed) {
      final b = bright(i, phase);
      if (b <= 0) continue;
      final k = among(at);
      paint.color = const Color(0xFFFFF6E2).withValues(alpha: (calm ? 0.45 : 0.85) * shown * b * k);
      canvas.drawCircle(at, r * (0.4 + 0.6 * k), paint);
    }
  }

  /// How clearly a star at [at] shows: among the words only as fine dust.
  double among(Offset at) => at.dy < spec.clear ? 0.34 : 1;

  /// A cloud about 60 wide, its flat foot on y = 0.
  static final Path _cloud = Path()
    ..addOval(Rect.fromCircle(center: const Offset(-13, -8), radius: 9))
    ..addOval(Rect.fromCircle(center: const Offset(1, -13), radius: 12.5))
    ..addOval(Rect.fromCircle(center: const Offset(15, -7.5), radius: 8.5))
    ..addRRect(RRect.fromLTRBR(-27, -10, 28, 1, const Radius.circular(5.5)));

  /// A few clouds on their slow way across. They thin out over the ends,
  /// where the words stand.
  void clouds(Canvas canvas, SceneLight light, double t, Color color, {double strength = 0.34}) {
    final span = w + 160 * u;
    final n = spec.clear > 0 ? math.max(3, (w / (250 * u)).round() + 1) : math.max(2, (w / (calm ? 300 * u : 430 * u)).round());
    for (var i = 0; i < n; i++) {
      final speed = (1.5 + (i % 3) * 0.55) * u;
      final x = ((i + 0.35) * span / n + t * speed) % span - 80 * u;
      final y = up(0.34 + 0.17 * ((i * 5) % 3)) + 4 * u;
      final edge = math.min(x, w - x) / (w * 0.22);
      final a = strength * (calm ? 0.42 : 0.45 + 0.55 * edge.clamp(0.0, 1.0));
      canvas
        ..save()
        ..translate(x, y)
        ..scale(u * (0.62 + 0.2 * ((i * 7) % 3)));
      canvas.drawPath(_cloud, Paint()..color = color.withValues(alpha: a));
      canvas.restore();
    }
  }

  /// A small flock that crosses now and then, by daylight.
  void birds(Canvas canvas, SceneLight light, double t) {
    final shown = ((light.day - 0.2) * 2.4).clamp(0.0, 1.0);
    if (shown <= 0 || calm) return;
    const every = 74.0, crossing = 52.0;
    final now = (t + 22) % every;
    if (now > crossing) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5 * math.max(u, 0.65)
      ..color = blend(const Color(0xFF2E2A4E), const Color(0xFFFFFFFF), (light.day * 2 - 0.9).clamp(0.0, 1.0))
          .withValues(alpha: 0.8 * shown);
    final x = lerpDouble(-60 * u, w + 60 * u, now / crossing)!;
    for (final (i, (dx, dy, k)) in const [(0.0, 0.0, 1.0), (-17.0, 7.0, 0.85), (-30.0, -4.0, 0.72), (-41.0, 10.0, 0.66)].indexed) {
      final beat = math.sin(t * 2.6 + i * 0.9) * 2.1;
      final s = u * k;
      final c = Offset(x + dx * u, up(0.42) + dy * u + math.sin(t * 0.4 + i) * 2 * u);
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - 7.5 * s, c.dy - (2.4 + beat) * s)
          ..quadraticBezierTo(c.dx - 3.4 * s, c.dy - (4.4 + beat * 0.5) * s, c.dx, c.dy)
          ..quadraticBezierTo(c.dx + 3.4 * s, c.dy - (4.4 + beat * 0.5) * s, c.dx + 7.5 * s, c.dy - (2.4 + beat) * s),
        paint,
      );
    }
  }

  // ── Land and water ──────────────────────────────────────────────────────

  /// Ground, waves, sand: everything under a gentle line.
  void under(Canvas canvas, Ridge ridge, Color top, [Color? bottom, double shift = 0]) {
    final paint = Paint();
    if (bottom == null) {
      paint.color = top;
    } else {
      paint.shader = Gradient.linear(Offset(0, ridge.y - ridge.height), Offset(0, h), [top, bottom]);
    }
    canvas.drawPath(ridge.path(w, h, shift), paint);
  }

  double wave(double t, double seconds, [double phase = 0]) => math.sin(t * 2 * math.pi / seconds + phase);
}

/// A soft line of hills or waves: three sines, so it never looks repeated.
class Ridge {
  Ridge(this.y, this.height, this.length, [this.seed = 0]);
  final double y;

  /// How far it swings, up and down.
  final double height;
  final double length;
  final double seed;

  double at(double x, [double shift = 0]) {
    final p = (x + shift) / length * 2 * math.pi;
    return y -
        height *
            (0.55 * math.sin(p + seed) + 0.3 * math.sin(p * 1.73 + seed * 2.3) + 0.15 * math.sin(p * 2.9 + seed * 4.1));
  }

  Path? _still;

  Path path(double w, double bottom, [double shift = 0]) =>
      shift == 0 ? _still ??= _draw(w, bottom, 0) : _draw(w, bottom, shift);

  Path _draw(double w, double bottom, double shift) {
    final step = math.max(4.0, length / 26);
    final path = Path()
      ..moveTo(-2, bottom + 1)
      ..lineTo(-2, at(-2, shift));
    var x = -2.0;
    while (x < w + 2) {
      x += step;
      path.lineTo(x, at(x, shift));
    }
    return path
      ..lineTo(x, bottom + 1)
      ..close();
  }
}
