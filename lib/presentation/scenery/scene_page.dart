import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../state/appearance.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'scenery.dart';
import 'top_bar.dart';

/// Words that stand straight on the sky.
const onSky = TextStyle(color: Colors.white, shadows: [Shadow(color: Color(0x59000000), blurRadius: 4)]);

/// A page that stands in the chosen place: the land lies along its bottom
/// and the sky goes up behind its title. What the page shows comes over it,
/// from the top. In a plain theme there is just the [child].
class ScenePage extends ConsumerStatefulWidget {
  const ScenePage({super.key, required this.child, required this.words, this.covered, this.panel = 0});
  final Widget child;

  /// Down to here words may stand in the sky.
  final double words;

  /// Down to here something lies over the sky just now, when that is more
  /// than [words]. The sun and all that flies glide below it.
  final double? covered;

  /// How wide a panel stands before the right end of the picture.
  final double panel;

  @override
  ConsumerState<ScenePage> createState() => _ScenePageState();
}

class _ScenePageState extends ConsumerState<ScenePage> {
  Size _size = Size.zero;

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(placeProvider);
    final window = SceneWindow.maybeOf(context);
    return Stack(fit: StackFit.expand, children: [
      if (place != null) LayoutBuilder(builder: (context, box) {
        // The keyboard comes up over the land; it doesn't push it up.
        final typing = View.of(context).viewInsets.bottom > 0;
        if (!typing || box.maxWidth != _size.width || box.maxHeight > _size.height) _size = box.biggest;
        final left = window?.left ?? 0;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: _size.height,
            maxHeight: _size.height,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.covered ?? widget.words),
              duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 700),
              curve: Curves.easeInOutCubic,
              builder: (context, covered, _) => Scenery(
                place: place,
                left: left,
                width: window?.width,
                covered: covered,
                frame: (size) => SceneSpec.page(size, left: left, right: size.width - widget.panel, words: widget.words),
              ),
            ),
          ),
        );
      }),
      widget.child,
    ]);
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
    return FadeSlideIn(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, textAlign: TextAlign.center, style: text.titleMedium?.merge(onSky)),
        const SizedBox(height: Space.xs),
        Text(message, textAlign: TextAlign.center, style: text.bodyMedium?.merge(onSky)),
        const SizedBox(height: Space.s),
        const SunNote(),
      ]),
    );
  }
}

/// When the sun goes down or comes up next.
class SunNote extends ConsumerWidget {
  const SunNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider).valueOrNull ?? DateTime.now();
    final next = ref.watch(sceneLightProvider).sky.nextAfter(now);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(next.sunrise ? PhosphorIconsBold.sunHorizon : PhosphorIconsBold.sun, size: 14, color: Colors.white, shadows: onSky.shadows),
      const SizedBox(width: Space.xs + 1),
      Flexible(
        child: Text(
          '${next.sunrise ? 'Sunrise' : 'Sunset'} ${DateFormat('h:mm a').format(next.at).toLowerCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.merge(onSky),
        ),
      ),
    ]);
  }
}
