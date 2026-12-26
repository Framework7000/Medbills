import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A part of the app that sleeps while nobody sees it. Asleep it keeps all
/// it holds (words typed, how far a list is scrolled), but none of it is
/// built again, whatever changes in the shop: after every sale the eight
/// other sections used to be made anew behind the one that was open. As soon
/// as it is [awake] it takes in everything it missed, in the same frame.
///
/// It has a [BuildScope] of its own, like a [LayoutBuilder], and decides
/// itself when what waits there is built.
class Sleeper extends SingleChildRenderObjectWidget {
  const Sleeper({super.key, required this.awake, required Widget super.child});
  final bool awake;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSleeper(awake);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderSleeper).awake = awake;

  @override
  SingleChildRenderObjectElement createElement() => _SleeperElement(this);
}

class _SleeperElement extends SingleChildRenderObjectElement {
  _SleeperElement(Sleeper super.widget);

  @override
  _RenderSleeper get renderObject => super.renderObject as _RenderSleeper;

  late final _waiting = BuildScope(scheduleRebuild: _wanted);

  @override
  BuildScope get buildScope => _waiting;

  bool _asked = false;

  /// Something in it is to be built again.
  void _wanted() {
    if (!mounted || !renderObject.awake || _asked) return;
    switch (SchedulerBinding.instance.schedulerPhase) {
      case SchedulerPhase.idle || SchedulerPhase.postFrameCallbacks:
        // Between frames the layout stays as it is, for whoever measures.
        _asked = true;
        SchedulerBinding.instance.scheduleFrameCallback((_) {
          _asked = false;
          if (mounted) renderObject.scheduleLayoutCallback();
        });
      default:
        renderObject.scheduleLayoutCallback();
    }
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject.buildWaiting = () => owner!.buildScope(this);
  }

  @override
  void unmount() {
    renderObject.buildWaiting = null;
    super.unmount();
  }
}

class _RenderSleeper extends RenderProxyBox with RenderObjectWithLayoutCallbackMixin {
  _RenderSleeper(this._awake);

  VoidCallback? buildWaiting;

  bool get awake => _awake;
  bool _awake;
  set awake(bool value) {
    if (value == _awake) return;
    _awake = value;
    // Awake it takes in what it missed. Before it sleeps it hears one last
    // time what is new: that it is out of sight.
    scheduleLayoutCallback();
  }

  @override
  void layoutCallback() => buildWaiting?.call();

  @override
  void performLayout() {
    runLayoutCallback();
    super.performLayout();
  }
}
