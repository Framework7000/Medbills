import 'dart:async';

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

/// The light over the shop just now. It moves on once a minute.
final sceneLightProvider = Provider<SceneLight>(
    (ref) => SceneLight(Sky.at(ref.watch(clockProvider).valueOrNull ?? DateTime.now())));

/// Moves every picture in the app: one slow clock for all of them. It stands
/// still until [start]ed (only main does), while no picture shows, and after
/// a few minutes without a touch or a key. Where drawing is slow it goes
/// calmer, and in the end stands still: the shop's work comes first.
class SceneClock extends ChangeNotifier {
  SceneClock._();
  static final instance = SceneClock._();

  static const rest = Duration(minutes: 5);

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
    if (_took.length < 60) return;
    // The middle one: a page that opens is slow anywhere and says nothing.
    _took.sort();
    final usual = _took[_took.length ~/ 2];
    _took.clear();
    if (usual < 20) return;
    _step == _normal ? _step = _calmer : _tooSlow = true;
    _turn();
  }

  /// How long the pictures have moved, in seconds.
  double get time => _time;
  double _time = 40;

  bool get isMoving => _timer != null;
  Timer? _timer;
  Duration? _running;
  bool _started = false;
  bool _shown = true;
  Duration _still = Duration.zero;
  AppLifecycleListener? _life;

  void start() {
    if (_started) return;
    _started = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    SchedulerBinding.instance.addTimingsCallback(_drawn);
    _life = AppLifecycleListener(onStateChange: (state) {
      _shown = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
      _turn();
    });
    _turn();
  }

  @visibleForTesting
  void stop() {
    if (!_started) return;
    _started = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    SchedulerBinding.instance.removeTimingsCallback(_drawn);
    _life?.dispose();
    _shown = true;
    _still = Duration.zero;
    _step = _normal;
    _tooSlow = false;
    _quickTill = 0;
    _took.clear();
    _turn();
  }

  void _pointer(PointerEvent _) => _awake();

  bool _key(KeyEvent _) {
    _awake();
    return false;
  }

  void _awake() {
    _still = Duration.zero;
    if (_timer == null) _turn();
  }

  void _turn() {
    final go = _started && _shown && !_tooSlow && hasListeners && _still < rest;
    final pace = go ? step : null;
    if (pace == _running) return;
    _running = pace;
    _timer?.cancel();
    _timer = pace == null ? null : Timer.periodic(pace, (_) => _tick(pace));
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
    _turn();
  }
}

/// A place, drawn to fill the space it is given.
class Scenery extends ConsumerWidget {
  const Scenery({
    super.key,
    required this.place,
    this.frame = SceneSpec.picture,
    this.left = 0,
    this.width,
    this.covered = 0,
    this.friends,
    this.still = false,
  });

  final Place place;

  /// How the picture is set out in its space.
  final SceneSpec Function(Size size) frame;

  /// Shows a part of a picture [width] wide, from [left] on: so one picture
  /// can run on behind widgets that stand side by side.
  final double left;
  final double? width;

  /// How far down something lies over the sky (see [SceneArt.paint]).
  final double covered;

  /// Who lives in it, if anyone.
  final Friends? friends;

  /// Only the light changes, nothing moves.
  final bool still;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Not behind another page, in a tab that isn't open, or against the
    // wish for stillness.
    final moves = !still &&
        ref.watch(appearanceProvider.select((a) => a.motion)) &&
        !reduceMotion(context) &&
        TickerMode.valuesOf(context).enabled &&
        Visibility.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ScenePainter(
          place: place,
          frame: frame,
          light: ref.watch(sceneLightProvider),
          left: left,
          width: width,
          covered: covered,
          friends: friends,
          moves: moves,
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.place,
    required this.frame,
    required this.light,
    required this.left,
    required this.width,
    required this.covered,
    required this.friends,
    required this.moves,
  }) : super(repaint: moves ? SceneClock.instance : null);

  final Place place;
  final SceneSpec Function(Size size) frame;
  final SceneLight light;
  final double left;
  final double? width;
  final double covered;
  final Friends? friends;
  final bool moves;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final art = place.art(frame(Size(width ?? size.width, size.height)));
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(-left, 0);
    final clock = SceneClock.instance;
    art.paint(canvas, light, clock.time, covered: covered, friends: friends);
    if (moves && (friends?.busy(clock.time) ?? false)) clock.hurry();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.place != place ||
      old.frame != frame ||
      old.light != light ||
      old.left != left ||
      old.width != width ||
      old.covered != covered ||
      old.friends != friends ||
      old.moves != moves;
}
