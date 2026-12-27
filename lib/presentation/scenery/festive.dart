import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/appearance.dart';
import '../widgets/brand_mark.dart';
import 'christmas.dart';
import 'prints.dart';
import 'scenery.dart';

/// A string of small coloured lights along the top of the window, in the
/// Christmas theme. They hang above the title and never blink: each takes
/// some seconds to come and go.
class FairyLights extends ConsumerWidget {
  const FairyLights({super.key, this.left = 0, this.hook = 0, this.busy = false});

  /// Where this piece of the string begins, seen from the window's left: the
  /// one over the rail and the one beside it make a single string.
  final double left;

  /// Where the two meet. The string is hung up there, so that no lamp is cut.
  final double hook;

  /// Whether there is work under them (see [Scenery.busy]).
  final bool busy;

  static const height = 17.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final may = picturesMove(context, ref), night = ref.watch(sceneLightProvider).night;
    return RepaintBoundary(
      child: ValueListenableBuilder(
        valueListenable: SceneClock.instance.easy,
        builder: (context, easy, _) => CustomPaint(
          size: const Size(double.infinity, height),
          painter: _Lights(
            left: left,
            hook: hook,
            night: night,
            moves: may && (easy || !busy),
            dpr: MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
    );
  }

  /// From one hook to the next, and how many lamps hang between them.
  static const _span = 126.0, _lamps = 6;

  /// The glow of a lamp reaches this far.
  static const _glow = 12.0;

  /// Lamps burn in three groups, one after the other.
  static const _groups = 3;

  /// Draws a piece of the string, [width] wide: with its wire and all lamps,
  /// or only the lamps of one [group], burning brightly.
  static void hang(Canvas canvas, double width, {required double left, required double hook, required double night, int? group}) {
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF123A2C).withValues(alpha: 0.75);
    // Only its own piece, with the glow of the lamps just beyond the ends.
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, -_glow, width, height + _glow))
      ..translate(hook - left, 0);
    final from = left - hook;
    for (var i = ((from - _glow) / _span).floor(); i * _span < from + width + _glow; i++) {
      final x = i * _span;
      if (group == null) canvas.drawPath(Path()..moveTo(x, -1)..quadraticBezierTo(x + _span / 2, 13, x + _span, -1), wire);
      for (var k = 0; k < _lamps; k++) {
        final n = i * _lamps + k;
        if (group != null && n % _groups != group) continue;
        final p = (k + 0.5) / _lamps, at = Offset(x + p * _span, -1 + 28 * p * (1 - p) + 2.6);
        if (group == null) {
          canvas.drawRect(Rect.fromCenter(center: at - const Offset(0, 2.6), width: 2, height: 2.2), Paint()..color = wire.color);
        }
        ChristmasArt.lamp(canvas, at, 2.5, n, night, on: group == null ? 0.5 : 1);
      }
    }
    canvas.restore();
  }

  /// The same as prints, as it burns just now: over all of them lies what is
  /// brighter, group by group.
  static void put(Canvas canvas, double width, {required double left, required double hook, required double night, required double dpr}) {
    void print(int? group, double opacity) => Prints.put(
          canvas,
          Prints.of(('lights', left, hook, night, group, width, dpr), Size(width, height + _glow), dpr,
              (c) => hang(c, width, left: left, hook: hook, night: night, group: group)),
          Offset.zero,
          dpr,
          opacity: opacity,
        );
    print(null, 1);
    for (var g = 0; g < _groups; g++) {
      final more = ChristmasArt.shine(g, SceneClock.instance.time) - 0.5;
      if (more > 0.02) print(g, math.min(1, more * 1.8));
    }
  }
}

class _Lights extends CustomPainter {
  _Lights({required this.left, required this.hook, required this.night, required this.moves, required this.dpr})
      : super(repaint: moves ? SceneClock.instance.slowly : null);
  final double left;
  final double hook;
  final double night;
  final bool moves;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) => FairyLights.put(canvas, size.width, left: left, hook: hook, night: night, dpr: dpr);

  @override
  bool shouldRepaint(_Lights old) =>
      old.left != left || old.hook != hook || old.night != night || old.moves != moves || old.dpr != dpr;
}

/// The shop's sign, in white on a picture. At Christmas it wears a hat.
class ShopSign extends ConsumerWidget {
  const ShopSign({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sign = BrandMark(color: Colors.white, size: size);
    if (ref.watch(placeProvider) != Place.christmas) return sign;
    return Stack(clipBehavior: Clip.none, children: [
      sign,
      Positioned(right: -size * 0.24, top: -size * 0.2, child: CustomPaint(size: Size.square(size * 0.62), painter: const _Hat())),
    ]);
  }
}

class _Hat extends CustomPainter {
  const _Hat();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 20)
      ..translate(10, 10)
      ..rotate(0.42)
      ..translate(-10, -10);
    canvas
      ..drawPath(
          Path()
            ..moveTo(1.6, 14.6)
            ..quadraticBezierTo(3.2, 3.4, 10.4, 2.4)
            ..quadraticBezierTo(16.6, 2, 19, 8.6)
            ..quadraticBezierTo(16.2, 7.2, 14.6, 8)
            ..quadraticBezierTo(16.8, 11, 17, 14.6)
            ..close(),
          Paint()..color = const Color(0xFFE2413C))
      ..drawRRect(RRect.fromLTRBR(0, 13, 18.6, 17.8, const Radius.circular(2.4)), Paint()..color = Colors.white)
      ..drawCircle(const Offset(19, 9.4), 2.7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Hat old) => false;
}

/// What to wish at this time of the year, or null on any other day.
String? wishFor(DateTime day) => switch ((day.month, day.day)) {
      (12, >= 24 && <= 26) => 'Merry Christmas',
      (12, 31) || (1, <= 2) => 'Happy New Year',
      _ => null,
    };

/// Something that stands outside: at Christmas a little snow lies on top of
/// it, from [inset] on at either side.
class SnowCapped extends ConsumerWidget {
  const SnowCapped({super.key, required this.child, this.inset = 9, this.insetRight});
  final Widget child;
  final double inset;
  final double? insetRight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The same tree in every theme: what is typed in [child] stays.
    return Stack(clipBehavior: Clip.none, children: [
      child,
      if (ref.watch(placeProvider) == Place.christmas)
        Positioned(
          left: inset,
          right: insetRight ?? inset,
          top: 0,
          child: const IgnorePointer(child: CustomPaint(size: Size(double.infinity, 1), painter: _Settled())),
        ),
    ]);
  }
}

class _Settled extends CustomPainter {
  const _Settled();

  @override
  void paint(Canvas canvas, Size size) {
    const depth = 5.0;
    final n = math.max(3, (size.width / 58).round()), step = size.width / n;
    final path = Path()
      ..moveTo(0, 1.4)
      ..quadraticBezierTo(step * 0.16, -depth, step * 0.62, -depth * 0.9);
    for (var i = 1; i < n; i++) {
      final x = i * step, high = i.isEven ? 1.36 : 1.08;
      path.quadraticBezierTo(x, -depth * high, x + step * 0.62, -depth * (i % 3 == 0 ? 0.7 : 0.94));
    }
    path
      ..quadraticBezierTo(size.width - step * 0.1, -depth * 0.86, size.width, 1.4)
      ..close();
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Settled old) => false;
}
