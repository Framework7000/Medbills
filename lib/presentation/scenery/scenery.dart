import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueNotifier, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/sky.dart';
import '../../state/appearance.dart';
import '../../state/providers.dart';
import '../widgets/common.dart' show reduceMotion;
import 'art.dart';
import 'friends.dart';
import 'light.dart';
import 'places.dart';
import 'prints.dart';

/// The light over the shop just now. It moves on every five minutes: a new
/// light is a new print of the picture.
final sceneLightProvider = Provider<SceneLight>((ref) {
  final now = ref.watch(clockProvider.select((c) {
    final t = c.valueOrNull ?? DateTime.now();
    return DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 5);
  }));
  return SceneLight(Sky.at(now));
});

/// Moves the pictures: one slow clock for all of them.
///
/// The shop's work comes first, so the clock finds out how long a moving
/// picture takes to draw on this device. Where it is light work ([easy]) the
/// picture goes on whatever happens. Elsewhere it stands still with every key,
/// click and scroll and moves on only after [quiet], goes calmer where drawing
/// is slow, and where that is not enough stands still for good. It also stands
/// still until [start]ed (only main does), while no picture shows, and once
/// nobody has touched the app for [rest].
class SceneClock extends ChangeNotifier {
  SceneClock._() {
    slowly = _Slowly(this);
  }
  static final instance = SceneClock._();

  static const quiet = Duration(seconds: 4);
  static Duration get rest => _plugged ? const Duration(minutes: 5) : const Duration(minutes: 2);

  /// Whether a moving picture is light work here: under half the time there
  /// is between two pictures on the screen, with room for all the rest.
  final easy = ValueNotifier<bool>(false);
  static const _light = 7.0, _notLight = 10.0;

  /// The same clock at half the pace: for the narrow strips behind titles.
  late final Listenable slowly;

  /// About 16 pictures a second: enough for things that drift. Something
  /// that comes over gets twice as many for as long as it takes, and on a
  /// computer where it is light work all of it does.
  Duration get step => _step == _normal && (_time < _quickTill || (easy.value && _plugged)) ? _quick : _step;

  /// A phone lives on its battery: there it goes slower and rests sooner.
  static bool get _plugged => switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
        _ => false,
      };
  Duration _step = _normal;
  static const _normal = Duration(milliseconds: 60),
      _quick = Duration(milliseconds: 32),
      _calmer = Duration(milliseconds: 125);
  double _quickTill = 0;

  /// Asks for more pictures a second for a moment.
  void hurry() => _quickTill = _time + 0.3;

  /// What the last frames took to draw, in milliseconds.
  final _took = <double>[];
  bool _tooSlow = false;

  void _drawn(List<FrameTiming> frames) {
    if (!isMoving) return;
    for (final f in frames) {
      drew(f.buildDuration + f.rasterDuration);
    }
  }

  @visibleForTesting
  void drew(Duration frame) {
    _took.add(frame.inMicroseconds / 1000);
    if (_took.length < 24) return;
    // The middle one: a page that opens is slow anywhere and says nothing.
    _took.sort();
    final usual = _took[_took.length ~/ 2];
    _took.clear();
    if (usual < _light) easy.value = true;
    if (usual > _notLight) easy.value = false;
    if (usual < 12) return _turn();
    _step == _normal && usual < 30 ? _step = _calmer : _tooSlow = true;
    _turn();
  }

  /// How long the pictures have moved, in seconds.
  double get time => _time;
  double _time = firstTime;
  static const firstTime = 40.0;

  bool get isMoving => _timer != null;
  Timer? _timer;
  Duration? _running;
  bool _started = false;
  bool _shown = true;
  Duration _still = Duration.zero;
  AppLifecycleListener? _life;

  /// Runs while somebody works.
  Timer? _work;
  bool get _working => _work?.isActive ?? false;

  /// Whether the app runs for real: not in a test.
  bool get isStarted => _started;

  /// How long nobody has touched the app, in any theme.
  Duration get untouched => _touched.elapsed;
  final _touched = Stopwatch()..start();

  void start() {
    if (_started) return;
    _started = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    SchedulerBinding.instance.addTimingsCallback(_drawn);
    _life = AppLifecycleListener(onStateChange: (state) {
      _shown = state == AppLifecycleState.resumed;
      // What the graphics card kept may be gone after a sleep.
      if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) Prints.clear();
      _turn();
    });
    // The app has enough to do while it opens.
    _work = Timer(quiet, _turn);
  }

  @visibleForTesting
  void stop() {
    if (!_started) return;
    _started = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    SchedulerBinding.instance.removeTimingsCallback(_drawn);
    _life?.dispose();
    _work?.cancel();
    _shown = true;
    _still = Duration.zero;
    _step = _normal;
    _tooSlow = false;
    easy.value = false;
    _quickTill = 0;
    _took.clear();
    _turn();
  }

  void _pointer(PointerEvent e) {
    if (e is PointerDownEvent || e is PointerSignalEvent || e is PointerPanZoomStartEvent) {
      working();
    } else if (_still >= rest) {
      // The mouse is moved: somebody is back.
      _still = Duration.zero;
      _turn();
    }
  }

  bool _key(KeyEvent _) {
    working();
    return false;
  }

  /// Somebody works: the picture keeps still for a while.
  void working() {
    _still = Duration.zero;
    _touched.reset();
    if (!_wanted || _tooSlow) return;
    if (easy.value) return _turn();
    _work?.cancel();
    _work = Timer(quiet, _turn);
    if (_timer != null) _turn();
  }

  /// Somebody called one who lives there: that is worth moving for.
  void play() {
    _still = Duration.zero;
    _work?.cancel();
    _turn();
  }

  void _turn() {
    final go = _started && _shown && !_tooSlow && (!_working || easy.value) && _wanted && _still < rest;
    final pace = go ? step : null;
    if (pace == _running) return;
    final stops = _running != null && pace == null;
    _running = pace;
    _timer?.cancel();
    _timer = pace == null ? null : Timer.periodic(pace, (_) => _tick(pace));
    // As it stands now it is put down as one print.
    if (stops) notifyListeners();
  }

  /// Somebody shows a picture.
  bool get _wanted => hasListeners || (slowly as _Slowly).hasListeners;

  void _tick(Duration passed) {
    _still += passed;
    if (_still >= rest) return _turn();
    _time += passed.inMilliseconds / 1000;
    notifyListeners();
    _halves();
    _turn();
  }

  late VoidCallback _halves;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _turn();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!_wanted) _work?.cancel();
    _turn();
  }
}

class _Slowly extends ChangeNotifier {
  _Slowly(this._clock) {
    _clock._halves = _tick;
  }
  final SceneClock _clock;
  bool _second = false;

  void _tick() {
    if (_second = !_second) notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _clock._turn();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!_clock._wanted) _clock._work?.cancel();
    _clock._turn();
  }
}

/// A place, drawn to fill the space it is given. It is a photo on the screen,
/// unless it [moves] and nobody works just now.
class Scenery extends ConsumerStatefulWidget {
  const Scenery({
    super.key,
    required this.place,
    this.frame = SceneSpec.picture,
    this.left = 0,
    this.width,
    this.friends,
    this.moves = false,
    this.busy = false,
    this.covered = 0,
  });

  final Place place;

  /// How the picture is set out in its space.
  final SceneSpec Function(Size size) frame;

  /// Shows a part of a picture [width] wide, from [left] on: so one picture
  /// can run on behind widgets that stand side by side.
  final double left;
  final double? width;

  /// Who lives in it, if anyone.
  final Friends? friends;

  /// Whether it may move at all.
  final bool moves;

  /// Somebody works before it just now: it goes on only where that is light
  /// work ([SceneClock.easy]).
  final bool busy;

  /// Down to here something lies over it (see [SceneArt.covered]).
  final double covered;

  @override
  ConsumerState<Scenery> createState() => _SceneryState();
}

class _SceneryState extends ConsumerState<Scenery> {
  final _last = _Standing();
  final _glide = Glide();

  @override
  void initState() {
    super.initState();
    SceneClock.instance.easy.addListener(_again);
  }

  void _again() => setState(() {});

  @override
  void dispose() {
    SceneClock.instance.easy.removeListener(_again);
    _last.forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Not behind another page, in a tab that isn't open, or against the
    // wish for stillness.
    final moves = widget.moves && (!widget.busy || SceneClock.instance.easy.value) && picturesMove(context, ref);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ScenePainter(
          place: widget.place,
          frame: widget.frame,
          light: ref.watch(sceneLightProvider),
          left: widget.left,
          width: widget.width,
          friends: widget.friends,
          moves: moves,
          covered: widget.covered,
          glide: _glide,
          dpr: MediaQuery.devicePixelRatioOf(context),
          last: _last,
        ),
      ),
    );
  }
}

/// Not behind another page, in a tab that isn't open, or against the wish for
/// stillness.
bool picturesMove(BuildContext context, WidgetRef ref) =>
    ref.watch(appearanceProvider.select((a) => a.motion)) &&
    !reduceMotion(context) &&
    TickerMode.valuesOf(context).enabled &&
    Visibility.of(context);

/// How far down something lies over the sky, following a bill that grows and
/// shrinks: what hangs there glides, it doesn't jump.
class Glide {
  double _from = 0, _to = 0, _since = double.negativeInfinity;
  static const _takes = 0.7;

  double _at(double t) {
    final p = ((t - _since) / _takes).clamp(0.0, 1.0);
    return _from + (_to - _from) * p * p * (3 - 2 * p);
  }

  /// Where it is at [t] seconds on its way to [goal].
  double to(double goal, double t) {
    if (goal != _to) {
      _from = _at(t);
      _to = goal;
      _since = t;
    }
    return _at(t);
  }

  bool moves(double t) => t - _since < _takes;

  /// Where it stands while the picture stands still.
  double get last => _to;
}

/// Puts [art] down, the part of it that [shown]: its still layers as prints,
/// named after [what], and over and between them what moves, as it is at [t].
void putScene(Canvas canvas, SceneArt art, SceneLight light, double t,
    {required Rect shown, required double dpr, required Object what, Friends? friends}) {
  ui.Image layer(String which, Rect part, void Function(Canvas canvas) draw) => Prints.of(
      (what, art.spec, light, part, dpr, which), part.size, dpr, (c) => draw(c..translate(-part.left, -part.top)));
  double even(double v) => (v * dpr).roundToDouble() / dpr;
  canvas
    ..save()
    ..clipRect(shown);
  Prints.put(canvas, layer('behind', shown, (c) => art.behind(c, light)), shown.topLeft, dpr);
  for (final v in art.veils(light)) {
    final part = Rect.fromLTRB(v.area.left.floorToDouble(), v.area.top.floorToDouble(), v.area.right, v.area.bottom);
    if (!part.overlaps(shown.inflate(20 * art.u))) continue;
    final (dx, dy, clear) = v.at(t);
    Prints.put(canvas, layer(v.name, part, v.draw), part.topLeft + Offset(dx, dy), dpr, opacity: clear);
  }
  art.twinkle(canvas, light, t);
  for (final thing in art.hung(light)) {
    final reach = thing.reach.ceilToDouble(), at = thing.at();
    final print = Prints.of((what, art.spec, light, dpr, thing.name), Size.square(reach * 2), dpr, (c) => thing.draw(c..translate(reach, reach)));
    Prints.put(canvas, print, Offset(even(at.dx - reach), even(at.dy - reach)), dpr);
  }
  art.drift(canvas, light, t);
  final landTop = (art.landTop.clamp(0, shown.height - 1) * dpr).floor() / dpr;
  final low = Rect.fromLTRB(shown.left, landTop, shown.right, shown.bottom);
  Prints.put(canvas, layer('land', low, (c) => art.land(c, light)), low.topLeft, dpr);
  art.alive(canvas, light, t, friends);
  if (friends != null) art.company(canvas, light, t, friends);
  canvas.restore();
}

/// The picture as it stood when it last stopped, with everyone in it.
class _Standing {
  Object? _what;
  ui.Image? _print;

  ui.Image of(Object what, ui.Image Function() make) {
    if (_print == null || _what != what) {
      final made = make();
      _print?.dispose();
      _print = made;
      _what = what;
    }
    return _print!;
  }

  void forget() {
    _print?.dispose();
    _print = _what = null;
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.place,
    required this.frame,
    required this.light,
    required this.left,
    required this.width,
    required this.friends,
    required this.moves,
    required this.covered,
    required this.glide,
    required this.dpr,
    required this.last,
  }) : super(repaint: moves ? SceneClock.instance : null);

  final Place place;
  final SceneSpec Function(Size size) frame;
  final SceneLight light;
  final double left;
  final double? width;
  final Friends? friends;
  final bool moves;
  final double covered;
  final Glide glide;
  final double dpr;
  final _Standing last;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final spec = frame(Size(width ?? size.width, size.height)), art = place.art(spec), clock = SceneClock.instance;
    final shown = Offset(left, 0) & size;
    void whole(Canvas canvas) {
      canvas
        ..save()
        ..translate(-left, 0);
      putScene(canvas, art, light, clock.time, shown: shown, dpr: dpr, what: place, friends: friends);
      canvas.restore();
    }

    if (moves && clock.isMoving) {
      art.covered = glide.to(covered, clock.time);
      if (friends != null) {
        art.meet(friends!, clock.time);
        if (friends!.busy(clock.time) || glide.moves(clock.time)) clock.hurry();
      }
      return whole(canvas);
    }
    // One photo of it all. A page that never moves shares it with others.
    final ui.Image print;
    if (friends == null) {
      art.covered = 0;
      print = Prints.of((place, spec, light, shown, dpr, 'whole'), size, dpr,
          (c) => art.paint(c..translate(-left, 0), light, SceneClock.firstTime));
    } else {
      art.covered = glide.last;
      print = last.of((place, spec, light, shown, dpr, clock.time), () => Prints.make(size, dpr, whole));
    }
    Prints.put(canvas, print, Offset.zero, dpr);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.place != place ||
      old.frame != frame ||
      old.light != light ||
      old.left != left ||
      old.width != width ||
      old.friends != friends ||
      old.moves != moves ||
      old.covered != covered ||
      old.dpr != dpr;
}
