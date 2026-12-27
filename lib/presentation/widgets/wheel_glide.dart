import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'speed_guard.dart';

/// Makes the mouse wheel glide. One notch of it is a jump of a hundred
/// pixels, and the eye loses the line it was on. The same way is handed on in
/// small steps instead, a third of it at once and all of it within about a
/// sixth of a second.
///
/// It stands before everything else ([ShopBinding]): every list has it, and
/// what a list does with the wheel stays as it is.
class WheelGlide {
  WheelGlide(this._hand);

  /// Hands one step on, as if the wheel had been turned by just that much.
  final void Function(PointerScrollEvent step) _hand;

  PointerScrollEvent? _wheel;
  Offset _left = Offset.zero;
  Duration? _last;
  int? _asked;

  /// The way left falls to a third in this many milliseconds.
  static const _pace = 42.0;

  /// Less than this is a fine wheel or a touchpad: that glides by itself.
  static const _notch = 30.0;

  /// Whether [event] is taken over; if not it goes on as it is.
  bool takes(PointerEvent event) {
    if (event is PointerDownEvent) _end();
    if (event is! PointerScrollEvent || event.kind != PointerDeviceKind.mouse) return false;
    final way = event.scrollDelta;
    if (way.distance < _notch) {
      _end();
      return false;
    }
    // The other way round: what was left is no longer wanted.
    final turned = way.dx * _left.dx + way.dy * _left.dy < 0;
    _left = turned ? way : _left + way;
    _wheel = event;
    if (_asked == null) {
      _last = null;
      _step(16);
      _ask();
    }
    return true;
  }

  void _ask() => _asked = _wheel == null ? null : SchedulerBinding.instance.scheduleFrameCallback(_frame);

  void _frame(Duration now) {
    _asked = null;
    if (_wheel == null) return;
    final last = _last;
    _last = now;
    _step(last == null ? 16 : (now - last).inMicroseconds / 1000);
    _ask();
  }

  void _step(double ms) {
    final wheel = _wheel!;
    var part = _left * (1 - math.exp(-ms / _pace));
    if ((_left - part).distance < 1.5) part = _left;
    // Whole pixels, so that letters stay sharp.
    final whole = part == _left ? part : Offset(part.dx.roundToDouble(), part.dy.roundToDouble());
    _left -= whole;
    if (_left == Offset.zero) _wheel = null;
    if (whole == Offset.zero) return;
    _hand(PointerScrollEvent(
      viewId: wheel.viewId,
      timeStamp: wheel.timeStamp,
      device: wheel.device,
      position: wheel.position,
      scrollDelta: whole,
      embedderId: wheel.embedderId,
    ));
  }

  void _end() {
    if (_asked case final id?) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _asked = null;
    _wheel = null;
    _left = Offset.zero;
  }
}

/// The app's connection to the device, with a mouse wheel that glides. Not
/// where movement is unwanted or would stutter: there it jumps as before.
class ShopBinding extends WidgetsFlutterBinding {
  ShopBinding._();
  static ShopBinding? _only;
  static void ensureInitialized() => _only ??= ShopBinding._();

  late final _glide = WheelGlide(super.handlePointerEvent);

  static final _desktop = !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
        _ => false,
      };

  bool get _wanted => _desktop && !SpeedGuard.instance.slow.value && !platformDispatcher.accessibilityFeatures.disableAnimations;

  @override
  void handlePointerEvent(PointerEvent event) {
    if (_wanted && _glide.takes(event)) return;
    super.handlePointerEvent(event);
  }
}
