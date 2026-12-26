import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Watches how long this device takes to draw while something moves. Where
/// movement would only stutter it is left out altogether: every page, list
/// and row is then simply there, which is the fastest a slow computer can be.
/// It is remembered, so the next time the app starts like that.
class SpeedGuard {
  SpeedGuard._();
  static final instance = SpeedGuard._();

  /// Whether this device is too slow for movement.
  final slow = ValueNotifier<bool>(false);

  /// Goes up when the app has become faster: every device gets a new chance.
  static const _round = 1;
  static const _key = 'device.slow';

  /// A frame that takes longer than this is late for the screen, and then
  /// some.
  static const _late = 22.0;

  bool _started = false, _watches = false;
  final _took = <double>[];
  int _last = 0;

  /// Reads what is known from before, then keeps watching.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      slow.value = (await SharedPreferences.getInstance()).getInt(_key) == _round;
    } catch (_) {
      // It is found out again.
    }
    if (slow.value) return;
    _watches = true;
    SchedulerBinding.instance.addTimingsCallback(_drawn);
  }

  void _drawn(List<FrameTiming> frames) {
    for (final f in frames) {
      drew(f.timestampInMicroseconds(FramePhase.vsyncStart), f.buildDuration, f.rasterDuration);
    }
  }

  @visibleForTesting
  void drew(int at, Duration build, Duration raster) {
    // Only frames that follow one another: something moves. A page that
    // opens is one long frame on any device and says nothing.
    final follows = at - _last < 90000;
    _last = at;
    if (!follows) return;
    _took.add(math.max(build.inMicroseconds, raster.inMicroseconds) / 1000);
    if (_took.length < 45) return;
    _took.sort();
    final usual = _took[_took.length ~/ 2];
    _took.clear();
    if (usual <= _late) return;
    slow.value = true;
    if (_watches) SchedulerBinding.instance.removeTimingsCallback(_drawn);
    _watches = false;
    unawaited(_remember());
  }

  Future<void> _remember() async {
    try {
      await (await SharedPreferences.getInstance()).setInt(_key, _round);
    } catch (_) {
      // It is found out again next time.
    }
  }

  @visibleForTesting
  void forget() {
    slow.value = false;
    _took.clear();
    _last = 0;
  }
}
