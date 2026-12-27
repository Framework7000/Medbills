import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../state/appearance.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'festive.dart';
import 'friends.dart';
import 'scenery.dart';
import 'top_bar.dart';

/// Words that stand straight on the sky.
const onSky = TextStyle(color: Colors.white, shadows: [Shadow(color: Color(0x59000000), blurRadius: 4)]);

/// Goes up by one with every bill that is done: those who live in the place
/// are pleased about it.
final cheerProvider = StateProvider<int>((ref) => 0);

/// A page that stands in the chosen place: the land lies along its bottom
/// and the sky goes up behind its title. What the page shows comes over it,
/// from the top. In a plain theme there is just the [child].
///
/// Two live there and keep whoever works here company. A click on the open
/// picture brings one of them over; they have a look at what is new on the
/// page, and turn to the mouse. Where drawing is not light work the picture
/// keeps still as soon as there is work to do (see [SceneClock]).
class ScenePage extends ConsumerStatefulWidget {
  const ScenePage({
    super.key,
    required this.child,
    required this.words,
    this.covered,
    this.panel = 0,
    this.inset = 0,
    this.answers = true,
    this.moves = true,
    this.busy = false,
  });
  final Widget child;

  /// Down to here words may stand in the sky.
  final double words;

  /// Down to here something lies over the sky just now, when that is more
  /// than [words]. The sun and all that flies glide below it.
  final double? covered;

  /// How wide a panel stands before the right end of the picture.
  final double panel;

  /// How much of the top a phone keeps for its clock and signs.
  final double inset;

  /// Whether the picture lies open, below [covered], to be clicked on.
  final bool answers;

  /// Whether it may move at all.
  final bool moves;

  /// Whether there is work on the page: not on an empty one.
  final bool busy;

  @override
  ConsumerState<ScenePage> createState() => _ScenePageState();
}

class _ScenePageState extends ConsumerState<ScenePage> {
  Size _size = Size.zero;
  final _friends = Friends();
  PointerDownEvent? _down;

  /// The place in the picture under the pointer, where it lies open.
  Offset? _open(Offset at) {
    final top = widget.covered == null || widget.covered! < widget.words ? widget.words : widget.covered!;
    if (!widget.answers || at.dy < top || at.dx > (context.size?.width ?? 0) - widget.panel) return null;
    return at + Offset(SceneWindow.maybeOf(context)?.left ?? 0, 0);
  }

  /// A short press that stayed where it was; a list that is scrolled is not
  /// meant for them. It only listens: every button gets its click as ever.
  void _up(PointerUpEvent e) {
    final down = _down;
    _down = null;
    if (down == null || down.pointer != e.pointer) return;
    if ((e.localPosition - down.localPosition).distance > 12 || e.timeStamp - down.timeStamp > const Duration(milliseconds: 450)) return;
    final at = _open(e.localPosition);
    if (at == null || !widget.moves || (widget.busy && !SceneClock.instance.easy.value)) return;
    _friends.call(at);
    // This click is for them, not work: the picture goes on at once.
    SceneClock.instance.play();
  }

  @override
  void didUpdateWidget(ScenePage old) {
    super.didUpdateWidget(old);
    if ((widget.covered ?? 0) > (old.covered ?? 0)) _friends.peek();
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(placeProvider);
    final window = SceneWindow.maybeOf(context), bleed = window?.bleed ?? 0;
    ref.listen(cheerProvider, (_, _) {
      _friends.cheer();
      SceneClock.instance.play();
    });
    ref.listen(placeProvider, (_, _) => _friends.forget());
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _down = e,
      onPointerUp: _up,
      onPointerHover: (e) => _friends.look = _open(e.localPosition),
      child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
        if (place != null)
          Positioned(
            left: -bleed,
            top: 0,
            right: 0,
            bottom: 0,
            child: LayoutBuilder(builder: (context, box) => _picture(context, place, box.biggest)),
          ),
        if (place == Place.christmas)
          Positioned(
            left: -bleed,
            right: 0,
            top: widget.inset,
            child: IgnorePointer(child: FairyLights(left: (window?.left ?? 0) - bleed, hook: window?.left ?? 0, busy: widget.busy)),
          ),
        widget.child,
      ]),
    );
  }

  Widget _picture(BuildContext context, Place place, Size room) {
    // The keyboard comes up over the land; it doesn't push it up.
    final typing = View.of(context).viewInsets.bottom > 0;
    if (room != _size && (!typing || room.width != _size.width || room.height > _size.height)) {
      _size = room;
      _friends.forget();
    }
    final window = SceneWindow.maybeOf(context);
    final left = window?.left ?? 0;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: _size.height,
        maxHeight: _size.height,
        child: Scenery(
          place: place,
          left: left - (window?.bleed ?? 0),
          width: window?.width,
          friends: _friends,
          moves: widget.moves,
          busy: widget.busy,
          covered: widget.covered ?? widget.words,
          frame: (size) => SceneSpec.page(size, left: left, right: size.width - widget.panel, words: widget.words),
        ),
      ),
    );
  }
}

/// What to do on an empty page, in the sky above the place, and when the sun
/// goes down or comes up.
class SkyWords extends StatelessWidget {
  const SkyWords({super.key, required this.title, required this.message});
  final String title;
  final String message;

  /// Its height, at the normal text size.
  static const height = 84.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SlideIn(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, textAlign: TextAlign.center, style: text.titleMedium?.merge(onSky)),
        const SizedBox(height: Space.xs),
        Text(message, textAlign: TextAlign.center, style: text.bodyMedium?.merge(onSky)),
        const SizedBox(height: Space.s),
        const SunNote(greets: true),
      ]),
    );
  }
}

/// When the sun goes down or comes up next.
class SunNote extends ConsumerWidget {
  const SunNote({super.key, this.greets = false});

  /// Says good morning first, by name.
  final bool greets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider).valueOrNull ?? DateTime.now();
    final next = ref.watch(sceneLightProvider).sky.nextAfter(now);
    final name = ref.watch(currentUserProvider)?.name.trim().split(' ').first ?? '';
    final wish = ref.watch(placeProvider) == Place.christmas ? wishFor(now) : null;
    final hello = wish ?? switch (now.hour) { >= 4 && < 12 => 'Good morning', >= 12 && < 17 => 'Good afternoon', _ => 'Good evening' };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(next.sunrise ? PhosphorIconsBold.sunHorizon : PhosphorIconsBold.sun, size: 14, color: Colors.white, shadows: onSky.shadows),
      const SizedBox(width: Space.xs + 1),
      Flexible(
        child: Text(
          '${greets ? '$hello${name.isEmpty || name.contains('@') ? '' : ', $name'} · ' : ''}'
          '${next.sunrise ? 'Sunrise' : 'Sunset'} ${DateFormat('h:mm a').format(next.at).toLowerCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.merge(onSky),
        ),
      ),
    ]);
  }
}
