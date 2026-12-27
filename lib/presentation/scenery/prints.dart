import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Pictures that are drawn once, kept, and then only put on the screen.
///
/// For every letter typed the whole window is drawn anew, with each tree and
/// each snowflake on it. As a print, a whole place costs no more than one
/// photo.
abstract final class Prints {
  /// Kept up to here, in bytes; what is on the screen stays in any case.
  static const _room = 64 << 20;
  static final _kept = <Object, _Print>{};
  static int _bytes = 0;

  /// How many were made: each is work, so it happens once.
  @visibleForTesting
  static int made = 0;

  /// The print called [key]; made with [draw] the first time it is wanted.
  static ui.Image of(Object key, Size size, double dpr, void Function(Canvas canvas) draw) {
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final found = _kept.remove(key);
    if (found != null) {
      _kept[key] = found..used = now; // the youngest again
      return found.image;
    }
    made++;
    final print = _Print(make(size, dpr, draw), now);
    _kept[key] = print;
    _bytes += print.bytes;
    while (_bytes > _room) {
      final oldest = _kept.entries.first;
      if (now - oldest.value.used < const Duration(seconds: 3)) break;
      _kept.remove(oldest.key);
      _drop(oldest.value);
    }
    return print.image;
  }

  /// A print of [size], sharp at [dpr] pixels a point, for the caller to
  /// keep and to throw away.
  static ui.Image make(Size size, double dpr, void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(dpr));
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(math.max(1, (size.width * dpr).ceil()), math.max(1, (size.height * dpr).ceil()));
    } finally {
      picture.dispose();
    }
  }

  /// Puts [image], printed at [dpr], down with its corner [at].
  static void put(Canvas canvas, ui.Image image, Offset at, double dpr, {double opacity = 1}) {
    final whole = Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      whole,
      at & (whole.size / dpr),
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
  }

  /// Throws all of them away: the next look makes them anew.
  static void clear() {
    _kept.values.toList().forEach(_drop);
    _kept.clear();
  }

  static void _drop(_Print print) {
    _bytes -= print.bytes;
    print.image.dispose();
  }
}

class _Print {
  _Print(this.image, this.used);
  final ui.Image image;
  Duration used;
  int get bytes => image.width * image.height * 4;
}
