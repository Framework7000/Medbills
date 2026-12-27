import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PipelineOwner, RenderProxyBox;

import '../theme.dart';
import 'common.dart' show reduceMotion;

/// Movement that explains what just happened: a page coming up, a place
/// opening or closing, a row leaving, the chosen part gliding over. Short, no
/// bounce, nothing that repeats, and none of it when the device asks for less
/// motion or is slow. Everything can be read and used from its first moment.
///
/// Every frame of it draws the whole window anew, so each has to be light:
/// things are moved, uncovered or veiled, never made half see-through (which
/// draws them apart and lays them over the rest, for twice the time).

/// Whether the section of the app this stands in is the one that is open.
class OpenSection extends InheritedWidget {
  const OpenSection({super.key, required this.open, required super.child});
  final bool open;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<OpenSection>()?.open ?? true;

  @override
  bool updateShouldNotify(OpenSection old) => old.open != open;
}

/// What a page shows below its title. It comes up the last few pixels when
/// the page or its section is opened; the title stays where it is.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Arrivals(turns: 0, child: Arrive(child: child));
}

/// Lets the [Arrive]s in it come one after the other: when they are first
/// shown, when their section is opened again and whenever [on] changes (the
/// filter that was tapped). What appears later, in a list that is scrolled
/// or searched, is simply there.
class Arrivals extends StatefulWidget {
  const Arrivals({super.key, required this.child, this.on, this.turns = 9});
  final Widget child;
  final Object? on;

  /// How many come after the first one; all later ones come with the last.
  final int turns;

  static const _takes = 170, _step = 14;

  @override
  State<Arrivals> createState() => _ArrivalsState();
}

class _ArrivalsState extends State<Arrivals> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
      vsync: this, duration: Duration(milliseconds: Arrivals._takes + Arrivals._step * widget.turns), value: 1);
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final open = OpenSection.of(context);
    if (open && !_open) _play();
    _open = open;
  }

  @override
  void didUpdateWidget(Arrivals old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _play();
  }

  // It begins a little on its way: the very first picture shows something.
  void _play() => reduceMotion(context) ? _clock.value = 1 : _clock.forward(from: 0.1);

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Arriving(clock: _clock, turns: widget.turns, child: widget.child);
}

class _Arriving extends InheritedWidget {
  const _Arriving({required this.clock, required this.turns, required super.child});
  final AnimationController clock;
  final int turns;

  @override
  bool updateShouldNotify(_Arriving old) => old.clock != clock || old.turns != turns;
}

/// One thing that comes in with [Arrivals]: up the last few pixels, out of
/// the colour of the page.
class Arrive extends SingleChildRenderObjectWidget {
  const Arrive({super.key, this.turn = 0, this.veil, this.around = 0, required Widget super.child});
  final int turn;

  /// What it lies on, if that is not the page itself.
  final Color? veil;

  /// How far its shadow goes.
  final double around;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final of = context.dependOnInheritedWidgetOfExactType<_Arriving>();
    return _RenderArrive(of?.clock, _turn(of), veil ?? AppColors.scaffold, around);
  }

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    final of = context.dependOnInheritedWidgetOfExactType<_Arriving>();
    (renderObject as _RenderArrive)
      ..clock = of?.clock
      ..turn = _turn(of)
      ..veil = veil ?? AppColors.scaffold
      ..around = around;
  }

  int _turn(_Arriving? of) => turn < (of?.turns ?? 0) ? turn : of?.turns ?? 0;
}

class _RenderArrive extends RenderProxyBox {
  _RenderArrive(this._clock, this.turn, this.veil, this.around);

  AnimationController? get clock => _clock;
  AnimationController? _clock;
  set clock(AnimationController? value) {
    if (value == _clock) return;
    if (attached) _clock?.removeListener(_tick);
    _clock = value;
    if (attached) value?.addListener(_tick);
  }

  int turn;
  Color veil;
  double around;
  static const _rise = 9.0;

  /// How far it has come, and how far when it was last drawn.
  double get _come {
    final clock = _clock;
    if (clock == null || clock.isCompleted) return 1;
    final since = clock.value * clock.duration!.inMilliseconds - turn * Arrivals._step;
    return Curves.easeOutCubic.transform((since / Arrivals._takes).clamp(0.0, 1.0));
  }

  double _drawn = 1;

  void _tick() {
    if (_come != _drawn) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock?.addListener(_tick);
  }

  @override
  void detach() {
    _clock?.removeListener(_tick);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final come = _drawn = _come, child = this.child;
    if (child == null || come == 1) return super.paint(context, offset);
    final at = offset + Offset(0, _rise * (1 - come));
    context.paintChild(child, at);
    context.canvas.drawRect((at & size).inflate(around), Paint()..color = veil.withValues(alpha: 1 - come));
  }
}

/// A page to which something travels from the page before (a [Hero]). Going
/// back the page itself is gone at once and the other can be used; only what
/// travels takes its time.
class TravelRoute<T> extends MaterialPageRoute<T> {
  TravelRoute({required super.builder});

  /// The same without travelling where movement is unwanted.
  static PageRoute<T> to<T>(BuildContext context, WidgetBuilder builder) =>
      reduceMotion(context) ? MaterialPageRoute<T>(builder: builder) : TravelRoute<T>(builder: builder);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildTransitions(
          BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      Offstage(offstage: animation.status == AnimationStatus.reverse, child: child);
}

/// A finished bill coming out of the printer: it slides down from under the
/// edge above it. Not when [play] is false: then it has long been printed.
class PrintedOut extends StatefulWidget {
  const PrintedOut({super.key, required this.child, this.play = true});
  final Widget child;
  final bool play;

  @override
  State<PrintedOut> createState() => _PrintedOutState();
}

class _PrintedOutState extends State<PrintedOut> with SingleTickerProviderStateMixin {
  late final _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  late final _eased = CurvedAnimation(parent: _out, curve: Curves.easeOutCubic);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.play && !reduceMotion(context)) _out.forward(from: 0);
  }

  @override
  void dispose() {
    _eased.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _eased,
        child: widget.child,
        builder: (context, child) => ClipRect(
          clipper: _BelowTop(_eased.value == 1),
          child: FractionalTranslation(translation: Offset(0, -0.5 * (1 - _eased.value)), child: child),
        ),
      );
}

/// Cuts only at the top edge (where the paper comes out); shadows at the
/// sides and below stay. Once [done] nothing is cut.
class _BelowTop extends CustomClipper<Rect> {
  const _BelowTop(this.done);
  final bool done;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-40, done ? -40 : 0, size.width + 40, size.height + 40);

  @override
  bool shouldReclip(_BelowTop old) => old.done != done;
}

/// A part of a page that comes and goes (a field, a row, a warning): its
/// place opens and closes softly instead of everything below it jumping.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.show, required this.child});
  final bool show;

  /// Read only while [show] is true: closing keeps what was last there.
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _open =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 180), value: widget.show ? 1 : 0);
  late final _eased = CurvedAnimation(parent: _open, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  late Widget _last = widget.child;

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (widget.show) _last = widget.child;
    if (widget.show == old.show) return;
    if (reduceMotion(context)) {
      _open.value = widget.show ? 1 : 0;
    } else {
      widget.show ? _open.forward() : _open.reverse();
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _open,
        builder: (context, _) =>
            _open.isDismissed ? const SizedBox(width: double.infinity) : _Closing(animation: _eased, leaving: !widget.show, child: _last),
      );
}

/// [child] (as wide as the page) with its height following [animation]. While it is [leaving] it can't be tapped or read out: it is
/// already gone.
class _Closing extends StatelessWidget {
  const _Closing({super.key, required this.animation, required this.leaving, required this.child});
  final Animation<double> animation;
  final bool leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: animation,
        child: IgnorePointer(
          ignoring: leaving,
          child: ExcludeFocus(excluding: leaving, child: ExcludeSemantics(excluding: leaving, child: child)),
        ),
        builder: (context, child) {
          final t = animation.value.clamp(0.0, 1.0);
          return ClipRect(
            // Fully open: shadows and floating labels are not cut.
            clipBehavior: t == 1 ? Clip.none : Clip.hardEdge,
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: t,
              child: SizedBox(width: double.infinity, child: child),
            ),
          );
        },
      );
}

/// A scrolling list whose rows close up when they are taken away, instead of
/// the rest jumping. Every row needs a key of its own; the rows that stay
/// keep their state.
class ClosingList extends StatefulWidget {
  const ClosingList({super.key, required this.rows, this.gap = Space.s, this.padding = EdgeInsets.zero, this.controller});
  final List<Widget> rows;
  final double gap;
  final EdgeInsets padding;
  final ScrollController? controller;

  @override
  State<ClosingList> createState() => _ClosingListState();
}

class _Row {
  _Row(this.key, this.child);
  final Key key;
  Widget child;

  /// Running while the row is on its way out.
  AnimationController? closing;
}

class _ClosingListState extends State<ClosingList> with TickerProviderStateMixin {
  late List<_Row> _rows = [for (final w in widget.rows) _Row(w.key!, w)];

  @override
  void didUpdateWidget(ClosingList old) {
    super.didUpdateWidget(old);
    final before = {for (final r in _rows) r.key: r};
    final now = <_Row>[];
    for (final w in widget.rows) {
      final row = before.remove(w.key!);
      if (row == null) {
        now.add(_Row(w.key!, w));
        continue;
      }
      // Came back while it was leaving: it simply stays.
      row.closing?.dispose();
      row
        ..closing = null
        ..child = w;
      now.add(row);
    }
    // What is left in [before] was taken away: it closes where it stood.
    if (before.isNotEmpty && !reduceMotion(context)) {
      for (var i = 0; i < _rows.length; i++) {
        final gone = before[_rows[i].key];
        if (gone == null) continue;
        final above = i == 0 ? -1 : now.indexOf(_rows[i - 1]);
        now.insert(above + 1, gone);
        gone.closing ??= _close(gone);
      }
    } else {
      for (final gone in before.values) {
        gone.closing?.dispose();
      }
    }
    _rows = now;
  }

  AnimationController _close(_Row row) {
    final controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 160), value: 1);
    controller.addStatusListener((status) {
      if (!status.isDismissed || !mounted || row.closing != controller) return;
      setState(() => _rows.remove(row));
      controller.dispose();
    });
    controller.reverse();
    return controller;
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.closing?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
        controller: widget.controller,
        padding: widget.padding,
        children: [
          for (final row in _rows)
            _Closing(
              key: row.key,
              animation: row.closing ?? kAlwaysCompleteAnimation,
              leaving: row.closing != null,
              child: Padding(padding: EdgeInsets.only(bottom: widget.gap), child: row.child),
            ),
        ],
      );
}

/// Settles a little when pressed (a button, a card), like a real key.
/// Taps go to [child] as before.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.enabled = true, this.scale = 0.975});
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final still = !widget.enabled || reduceMotion(context);
    return Listener(
      onPointerDown: (e) {
        if (!still && e.buttons == kPrimaryButton) _set(true);
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !still ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 70 : 140),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class SlidingOption<T> {
  const SlidingOption({required this.value, required this.label, required this.icon, this.key});
  final T value;
  final String label;
  final IconData icon;
  final Key? key;
}

/// One out of a few, side by side in one row: the marked part glides to the
/// one chosen, so the eye sees what changed.
class SlidingOptions<T> extends StatelessWidget {
  const SlidingOptions({super.key, required this.options, required this.value, required this.onChanged});
  final List<SlidingOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final chosen = options.indexWhere((o) => o.value == value);
    final duration = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Stack(children: [
        if (chosen >= 0)
          Positioned.fill(
            child: AnimatedAlign(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: Alignment(options.length == 1 ? 0 : -1 + 2 * chosen / (options.length - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / options.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: AppColors.primaryContainer, borderRadius: BorderRadius.circular(9)),
                ),
              ),
            ),
          ),
        Row(children: [
          for (final (i, o) in options.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == chosen,
                child: InkWell(
                  key: o.key,
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onChanged(o.value),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 54),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: i == chosen ? 1 : 0),
                        duration: duration,
                        builder: (_, t, _) {
                          final color = Color.lerp(AppColors.muted, AppColors.primary, t)!;
                          return Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                            Icon(o.icon, size: 19, color: color),
                            const SizedBox(height: 3),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(o.label,
                                  maxLines: 1,
                                  style: text.labelMedium?.copyWith(
                                      color: color, fontWeight: i == chosen ? FontWeight.w600 : FontWeight.w500)),
                            ),
                          ]);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}
