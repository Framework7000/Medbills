import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';

import '../theme.dart';
import 'common.dart' show reduceMotion;

/// Movement that explains what just happened: a place opening or closing, a
/// row leaving, the chosen part gliding over. Short, no bounce, nothing that
/// repeats, and none of it when the device asks for less motion.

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
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: widget.show ? 1 : 0);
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

/// [child] (as wide as the page) with its height and opacity following
/// [animation]. While it is [leaving] it can't be tapped or read out: it is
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
              child: SizedBox(width: double.infinity, child: Opacity(opacity: t, child: child)),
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
    final controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 200), value: 1);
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
        duration: Duration(milliseconds: _down ? 90 : 180),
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
    final duration = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220);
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

/// Paper coming out from under what is above it: slides down into place once,
/// its top edge appearing last, like a bill from a printer. Everything on it
/// can be used from the first moment.
class PrintedOut extends StatefulWidget {
  const PrintedOut({super.key, required this.child, this.play = true});
  final Widget child;
  final bool play;

  @override
  State<PrintedOut> createState() => _PrintedOutState();
}

class _PrintedOutState extends State<PrintedOut> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  // It waits for the page itself to arrive (and the tick to start).
  late final _eased = CurvedAnimation(parent: _controller, curve: const Interval(0.22, 1, curve: Curves.easeOutCubic));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    widget.play && !reduceMotion(context) ? _controller.forward() : _controller.value = 1;
  }

  @override
  void dispose() {
    _eased.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _eased,
        child: widget.child,
        builder: (context, child) {
          final t = _eased.value;
          return ClipRect(
            clipper: _BelowTop(t == 1),
            child: Opacity(
              opacity: (t * 2.5).clamp(0.0, 1.0),
              child: FractionalTranslation(translation: Offset(0, -0.55 * (1 - t)), child: child),
            ),
          );
        },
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
