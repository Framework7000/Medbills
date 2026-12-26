import 'dart:async';
import 'dart:ui' as ui;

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

/// Moves the picture behind an empty page: one slow clock for all of them.
///
/// The shop's work comes first. With every key, click and scroll the picture
/// stands still at once, and moves on only after [quiet]. It stands still
/// until [start]ed (only main does), while no picture shows, and once nobody
/// has touched the app for [rest]. Where drawing is slow it goes calmer, and
/// where that is not enough it stands still for good.
class SceneClock extends ChangeNotifier {
  SceneClock._();
  static final instance = SceneClock._();

  static const quiet = Duration(seconds: 4);
  static const rest = Duration(minutes: 2);

  /// About 16 pictures a second: enough for things that drift. Something
  /// that comes over gets twice as many for as long as it takes.
  Duration get step => _step == _normal && _time < _quickTill ? _quick : _step;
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
    if (usual < 12) return;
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
    if (!hasListeners || _tooSlow) return;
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
    final go = _started && _shown && !_tooSlow && !_working && hasListeners && _still < rest;
    final pace = go ? step : null;
    if (pace == _running) return;
    final stops = _running != null && pace == null;
    _running = pace;
    _timer?.cancel();
    _timer = pace == null ? null : Timer.periodic(pace, (_) => _tick(pace));
    // As it stands now it is put down as one print.
    if (stops && hasListeners) notifyListeners();
  }

  void _tick(Duration passed) {
    _still += passed;
    if (_still >= rest) return _turn();
    _time += passed.inMilliseconds / 1000;
    notifyListeners();
    _turn();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _turn();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _work?.cancel();
    _turn();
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

  /// Whether it may move at all: only behind an open, empty page.
  final bool moves;

  @override
  ConsumerState<Scenery> createState() => _SceneryState();
}

class _SceneryState extends ConsumerState<Scenery> {
  final _last = _Standing();

  @override
  void dispose() {
    _last.forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Not behind another page, in a tab that isn't open, or against the
    // wish for stillness.
    final moves = widget.moves &&
        ref.watch(appearanceProvider.select((a) => a.motion)) &&
        !reduceMotion(context) &&
        TickerMode.valuesOf(context).enabled &&
        Visibility.of(context);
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
          dpr: MediaQuery.devicePixelRatioOf(context),
          last: _last,
        ),
      ),
    );
  }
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
  final double dpr;
  final _Standing last;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final spec = frame(Size(width ?? size.width, size.height)), art = place.art(spec), clock = SceneClock.instance;
    final shown = Offset(left, 0) & size;

    // The two layers that stand still, as prints of the part that shows.
    final landTop = (art.landTop.clamp(0, size.height - 1) * dpr).floor() / dpr;
    ui.Image layer(String which, Rect part, void Function(Canvas canvas) draw) =>
        Prints.of((place, spec, light, part, dpr, which), part.size, dpr, (c) => draw(c..translate(-part.left, -part.top)));
    void whole(Canvas canvas, double t) {
      Prints.put(canvas, layer('behind', shown, (c) => art.behind(c, light)), shown.topLeft, dpr);
      canvas
        ..save()
        ..clipRect(shown);
      art.drift(canvas, light, t);
      canvas.restore();
      final low = Rect.fromLTRB(shown.left, landTop, shown.right, shown.bottom);
      Prints.put(canvas, layer('land', low, (c) => art.land(c, light)), low.topLeft, dpr);
      canvas
        ..save()
        ..clipRect(shown);
      art.alive(canvas, light, t, friends);
      if (friends != null) art.company(canvas, light, t, friends!);
      canvas.restore();
    }

    if (moves && clock.isMoving) {
      if (friends != null) {
        art.meet(friends!, clock.time);
        if (friends!.busy(clock.time)) clock.hurry();
      }
      canvas
        ..save()
        ..translate(-left, 0);
      whole(canvas, clock.time);
      canvas.restore();
      return;
    }
    // One photo of it all. A page that never moves shares it with others.
    final print = friends == null
        ? layer('whole', shown, (c) => art.paint(c, light, SceneClock.firstTime))
        : last.of((place, spec, light, shown, dpr, clock.time),
            () => Prints.make(size, dpr, (c) => whole(c..translate(-left, 0), clock.time)));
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
      old.dpr != dpr;
}
