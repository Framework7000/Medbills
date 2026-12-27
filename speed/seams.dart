// Draws every place in many sizes with the engine of the device it runs on and
// looks for what does not belong there: a row, a column or single points that
// differ from all around them. Run on Android by .github/workflows/speed.yml.
//
// It was made for a stray line across the picture on Android (1.6.0, 1.7.0):
// a gradient over three colours goes wrong there just where one pair of them
// ends (`paintSteps` in scenery/art.dart). The same is drawn that way too, to
// show that it would be found.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:nuskha_pms/domain/services/sky.dart';
import 'package:nuskha_pms/presentation/scenery/art.dart';
import 'package:nuskha_pms/presentation/scenery/light.dart';
import 'package:nuskha_pms/presentation/scenery/places.dart';
import 'package:nuskha_pms/presentation/scenery/prints.dart';

// ignore: avoid_print
void say(String line) => print('seams: $line');

/// What is wrong in a picture: rows, columns, points.
class Found {
  int pictures = 0, lines = 0, points = 0;
  final where = <String>[];

  @override
  String toString() => '$pictures pictures, a stray line in $lines, stray points in $points';
}

Future<void> look(Found found, String name, Size size, double dpr, void Function(Canvas canvas) draw, {double top = 0, double bottom = double.infinity}) async {
  final image = Prints.make(size, dpr, draw);
  final data = (await image.toByteData())!.buffer.asUint8List();
  final w = image.width, h = image.height;
  image.dispose();
  found.pictures++;
  bool apart(int a, int b, int more) =>
      (data[a] - data[b]).abs() > more ||
      (data[a + 1] - data[b + 1]).abs() > more ||
      (data[a + 2] - data[b + 2]).abs() > more ||
      (data[a + 3] - data[b + 3]).abs() > more;
  bool odd(int at, int before, int after) => apart(at, before, 6) && apart(at, after, 6) && !apart(before, after, 4);
  String? line;
  for (var y = 1; y < h - 1 && line == null; y++) {
    var n = 0;
    for (var k = 1; k < 20; k++) {
      final at = (y * w + w * k ~/ 20) * 4;
      if (odd(at, at - w * 4, at + w * 4)) n++;
    }
    if (n >= 6) line = 'row $y of $h, ${data.sublist((y * w + 2) * 4, (y * w + 2) * 4 + 4)} and ${data.sublist((y * w + w - 3) * 4, (y * w + w - 3) * 4 + 4)}';
  }
  for (var x = 1; x < w - 1 && line == null; x++) {
    var n = 0;
    for (var k = 1; k < 20; k++) {
      final at = ((h * k ~/ 20) * w + x) * 4;
      if (odd(at, at - 4, at + 4)) n++;
    }
    if (n >= 6) line = 'column $x of $w';
  }
  // Points stand alone where everything else is smooth.
  var points = 0;
  Offset? first;
  final from = math.max(1, (top * dpr).ceil()), to = bottom.isFinite ? math.min(h - 1, (bottom * dpr).floor()) : h - 1;
  for (var y = from; y < to; y++) {
    for (var x = 1; x < w - 1; x++) {
      final at = (y * w + x) * 4;
      if (odd(at, at - w * 4, at + w * 4) && odd(at, at - 4, at + 4)) {
        points++;
        first ??= Offset(x / dpr, y / dpr);
      }
    }
  }
  if (line != null) found.lines++;
  // One or two may be the tip of something: nobody sees them.
  if (points > 2) found.points++;
  if ((line != null || points > 0) && found.where.length < 5) {
    found.where.add('$name ${size.width} x ${size.height} at $dpr: ${line ?? ''}${points > 0 ? ' $points points, one at ${first!.dx.round()}, ${first.dy.round()}' : ''}');
  }
}

/// The sky and a glow the way they were drawn up to 1.7.0.
void before(Canvas canvas, Size size, double end, double middle) {
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, end),
          const [Color(0xFF0D5C80), Color(0xFF1D7383), Color(0xFFBCE3CB)], [0, middle, 1]),
  );
  final at = Offset(size.width * 0.6, size.height * 0.3);
  canvas.drawCircle(
    at,
    70,
    Paint()
      ..shader = ui.Gradient.radial(at, 70,
          const [Color(0x99FFF1BE), Color(0x37FFF1BE), Color(0x00FFF1BE)], const [0, 0.42, 1]),
  );
}

Iterable<(Size, double)> sizes(double step) sync* {
  for (var tall = 560.0; tall <= 960; tall += step) {
    yield (Size(320, tall), 1);
    yield (Size(412, tall + 4), 1);
  }
  for (var tall = 700.0; tall <= 960; tall += step * 5) {
    yield (Size(412, tall), 2.625);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFF14493D)));
  await Future<void>.delayed(const Duration(seconds: 2));
  final clock = Stopwatch()..start();
  say('Impeller: ${ui.ImageFilter.isShaderFilterSupported}');

  final old = Found();
  for (final (size, dpr) in sizes(9)) {
    final end = size.height * 0.86;
    await look(old, 'the old way', size, dpr, (c) => before(c, size, end, 0.56), bottom: end);
  }
  say('the old way: $old');
  old.where.forEach(say);

  final now = Found();
  for (final place in Place.values) {
    final here = Found();
    for (final hour in const [8.0, 12.0, 17.2]) {
      final light = SceneLight(
          Sky.at(DateTime.utc(2026, 12, 27).add(Duration(minutes: (hour * 60).round())).subtract(const Duration(hours: 5, minutes: 30))));
      for (final (size, dpr) in sizes(27)) {
        for (final words in const [1.0, 210.0]) {
          final art = place.art(SceneSpec.page(size, left: 0, words: words));
          void smooth(Canvas canvas) {
            art.behind(canvas, light);
            for (final v in art.veils(light)) {
              v.draw(canvas);
            }
            for (final thing in art.hung(light)) {
              final at = thing.at();
              canvas
                ..save()
                ..translate(at.dx, at.dy);
              thing.draw(canvas);
              canvas.restore();
            }
          }

          // Stars are points too: they are none of our business here.
          final stars = place == Place.space || light.night > 0;
          await look(here, '${place.name} at $hour', size, dpr, smooth, bottom: stars ? 0 : double.infinity);
          if (dpr > 1) continue;
          await look(here, '${place.name} at $hour, with its land', size, dpr, (c) => art.paint(c, light, 40), bottom: 0);
        }
      }
    }
    say('${place.name}: $here');
    here.where.forEach(say);
    now
      ..pictures += here.pictures
      ..lines += here.lines
      ..points += here.points;
  }
  say('all places: $now; ${clock.elapsed.inSeconds} s');
  say('done: ${now.lines + now.points == 0 ? 'all right' : 'something is wrong'}');
}
