import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The app's own mark in one colour: a chemist's bill with a capsule before
/// it. The icon on the desktop and on the phone is the same drawing in full
/// colour (scripts/app_icon.js).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _Mark(color)));
}

class _Mark extends CustomPainter {
  const _Mark(this.color);
  final Color color;

  /// The square of the drawing it stands in.
  static const _frame = Rect.fromLTRB(150, 150, 892, 892);
  static final _shape = _draw();

  static Path _draw() {
    // Paper with a torn edge below.
    const left = 196.0, right = 664.0, top = 150.0, bottom = 862.0, deep = 52.0, corner = 62.0, tooth = (right - left) / 6;
    final paper = Path()
      ..moveTo(left, bottom - deep)
      ..lineTo(left, top + corner)
      ..quadraticBezierTo(left, top, left + corner, top)
      ..lineTo(right - corner, top)
      ..quadraticBezierTo(right, top, right, top + corner)
      ..lineTo(right, bottom - deep);
    for (var x = right - tooth / 2; x > left; x -= tooth) {
      paper
        ..lineTo(x, bottom)
        ..lineTo(x - tooth / 2, bottom - deep);
    }
    paper.close();

    // The capsule leans; its lower half is hollow.
    const wall = 42.0;
    final lean = (Matrix4.translationValues(652, 686, 0)..rotateZ(-math.pi / 4)).storage;
    Path capsule(double more, {bool half = false}) {
      final box = Rect.fromCenter(center: Offset.zero, width: 462, height: 226).inflate(more), end = Radius.circular(box.height / 2);
      return (Path()
            ..addRRect(RRect.fromLTRBAndCorners(box.left, box.top, half ? -wall / 2 : box.right, box.bottom,
                topLeft: end, bottomLeft: end, topRight: half ? Radius.zero : end, bottomRight: half ? Radius.zero : end)))
          .transform(lean);
    }

    RRect bar(double x, double y, double wide) => RRect.fromLTRBR(x, y, x + wide, y + 54, const Radius.circular(27));
    final cut = Path()
      ..addRRect(RRect.fromLTRBR(383, 236, 477, 492, const Radius.circular(20)))
      ..addRRect(bar(260, 560, 240))
      ..addRRect(bar(260, 662, 130));
    final across = Path()..addRRect(RRect.fromLTRBR(302, 317, 558, 411, const Radius.circular(20)));

    Path less(Path a, Path b) => Path.combine(PathOperation.difference, a, b);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(less(less(less(paper, cut), across), capsule(40)), Offset.zero)
      ..addPath(less(capsule(0), capsule(-wall, half: true)), Offset.zero);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / _frame.width;
    canvas
      ..save()
      ..scale(k)
      ..translate(-_frame.left, -_frame.top)
      ..drawPath(_shape, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_Mark old) => old.color != color;
}
