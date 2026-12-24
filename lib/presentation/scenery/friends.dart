import 'dart:math' as math;
import 'dart:ui';

/// One that lives in a picture. By itself it goes from one resting place to
/// another; called, it comes over, is pleased for a moment, and goes on.
class Friend {
  Friend(this._random);
  final math.Random _random;

  Offset _from = Offset.zero;
  Offset _at = Offset.zero;
  Offset? _goal;
  double _left = -100;
  double _takes = 0;
  double _goesOn = 0;
  double _pleased = -100;
  double _pace = 60;
  bool _called = false;

  /// Which way it looks.
  bool right = true;

  /// Where it was last seen, and where it is going.
  Offset get at => _at;
  Offset get goal => _goal ?? _at;

  /// How far it has come on its way: 1 once it is there.
  double way(double t) => _takes <= 0 ? 1 : ((t - _left) / _takes).clamp(0.0, 1.0);
  bool moves(double t) => way(t) < 1;

  /// How long its way is.
  double get length => (goal - _from).distance;

  /// Seconds since it was last called.
  double sinceCalled(double t) => _called ? t - _left : 1000;

  /// 0 to 1 while it is pleased, else null.
  double? pleased(double t) {
    final p = (t - _pleased) / 2.2;
    return p >= 0 && p <= 1 ? p : null;
  }

  /// Where it is at [t] seconds. It may rest at [places], none of them above
  /// [below]; [pace] is in pixels a second, and its way bends up by [bend].
  Offset live(double t, List<Offset> places, {required double pace, required double stay, double bend = 0, double below = 0}) {
    _pace = pace;
    if (_goal == null) {
      _goal = _from = _at = _place(places, below);
      _takes = 0;
      _goesOn = t + stay * (0.4 + _random.nextDouble());
      right = _random.nextBool();
    }
    final p = way(t);
    if (p < 1) {
      final e = p * p * (3 - 2 * p);
      final over = Offset.lerp(_from, goal, 0.5)! - Offset(0, length * bend * 2);
      return _at = Offset.lerp(Offset.lerp(_from, over, e), Offset.lerp(over, goal, e), e)!;
    }
    _at = goal;
    if (t >= _goesOn || _at.dy < below) {
      _called = false;
      _go(_place(places, below), t);
      _goesOn = t + _takes + stay * (0.6 + 0.8 * _random.nextDouble());
    }
    return _at;
  }

  Offset _place(List<Offset> places, double below) {
    final open = [for (final p in places) if (p.dy >= below && (p - _at).distance > 1) p];
    return open.isEmpty ? places.reduce((a, b) => a.dy > b.dy ? a : b) : open[_random.nextInt(open.length)];
  }

  void _go(Offset to, double t) {
    _from = _at;
    _goal = to;
    _left = t;
    _takes = math.max(0.35, length / _pace);
    if ((to.dx - _at.dx).abs() > 1) right = to.dx > _at.dx;
  }

  /// Comes [to] a place, and is pleased there (or only has a look).
  void come(Offset to, double t, {bool gladly = true}) {
    _go(to, t);
    _called = true;
    _goesOn = t + _takes + 2.8;
    if (gladly) please(t + _takes * 0.92);
  }

  void please(double t) => _pleased = t;

  /// Turns to a place without going there.
  void turnTo(Offset look) {
    if ((look.dx - _at.dx).abs() > 8) right = look.dx > _at.dx;
  }

  /// Starts anew: the picture has another size.
  void forget() {
    _goal = null;
    _left = _pleased = -100;
    _called = false;
  }
}

/// The two that live in a place: one in the air (or the water), one on the
/// ground. They keep whoever works here company: a click on the open picture
/// brings one of them over.
class Friends {
  Friends([int? seed]) : this._(math.Random(seed));
  Friends._(math.Random random)
      : air = Friend(random),
        ground = Friend(random);
  final Friend air;
  final Friend ground;

  /// Where the mouse is over the picture; whoever rests looks there.
  Offset? look;

  Offset? _call;
  bool _peek = false, _cheer = false;
  double _peeked = -100;

  /// Someone clicked on the open picture.
  void call(Offset at) => _call = at;

  /// Something new came on the bill: the one in the air has a look.
  void peek() => _peek = true;

  /// A bill is done: both are pleased.
  void cheer() => _cheer = true;

  void forget() {
    air.forget();
    ground.forget();
  }

  /// Answers what happened since the last picture.
  void meet(double t, {required bool Function(Offset at) onGround, required Offset Function(Offset at, bool ground) within, required Offset peekAt}) {
    final call = _call;
    if (call != null) {
      final ground = onGround(call);
      (ground ? this.ground : air).come(within(call, ground), t);
      _call = null;
    }
    if (_cheer) {
      air.please(t + 0.4);
      ground.please(t + 0.9);
      _cheer = _peek = false;
    }
    if (_peek) {
      // Not for every single one: it is company, not a bell.
      if (t - _peeked > 18 && !air.moves(t)) {
        air.come(peekAt, t, gladly: false);
        _peeked = t;
      }
      _peek = false;
    }
    final look = this.look;
    if (look != null) {
      for (final f in [air, ground]) {
        if (!f.moves(t)) f.turnTo(look);
      }
    }
  }

  /// Whether one of them is on its way: worth more pictures a second.
  bool busy(double t) => air.moves(t) || ground.moves(t) || air.pleased(t) != null || ground.pleased(t) != null;
}
