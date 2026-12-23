import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/appearance.dart';
import '../theme.dart';
import 'art.dart';
import 'places.dart';
import 'scenery.dart';

/// The title bar of every screen. In a theme with a place, its picture runs
/// on behind the title; in a plain one it is a plain white bar.
class TopBar extends ConsumerWidget implements PreferredSizeWidget {
  const TopBar({super.key, this.title, this.actions, this.bottom, this.onPage = false});

  final Widget? title;
  final List<Widget>? actions;

  /// A strip of its own along the lower edge.
  final PreferredSizeWidget? bottom;

  /// Whether the page itself stands in the place (see ScenePage): its sky
  /// goes on behind the title.
  final bool onPage;

  double get _strip => bottom?.preferredSize.height ?? 0;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + _strip);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(placeProvider);
    if (place == null) return AppBar(title: title, actions: actions, bottom: bottom);
    return Theme(
      data: onScenery(Theme.of(context)),
      child: AppBar(
        title: title,
        actions: actions,
        bottom: bottom,
        flexibleSpace: onPage
            ? null
            : Padding(
                padding: EdgeInsets.only(bottom: _strip),
                child: SceneStrip(
                  place: place,
                  // Roughly the room the buttons take.
                  buttons: [for (final a in actions ?? const <Widget>[]) a is IconButton ? 48.0 : 150.0].fold(0, (a, b) => a + b),
                  hang: _strip == 0,
                  edge: _strip == 0 ? AppColors.scaffold : AppColors.primaryContainer,
                ),
              ),
      ),
    );
  }
}

/// White words and icons, for whatever stands on a picture.
ThemeData onScenery(ThemeData theme) {
  const white = Colors.white;
  final title = theme.appBarTheme.titleTextStyle?.copyWith(
    color: white,
    shadows: const [Shadow(color: Color(0x59000000), blurRadius: 4)],
  );
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: white,
      iconTheme: const IconThemeData(color: white),
      actionsIconTheme: const IconThemeData(color: white),
      titleTextStyle: title,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
    ),
    textButtonTheme: TextButtonThemeData(
      style: theme.textButtonTheme.style?.copyWith(
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? white.withValues(alpha: 0.6) : white),
        overlayColor: WidgetStatePropertyAll(white.withValues(alpha: 0.14)),
      ),
    ),
    // The one filled button a bar may have: white, in the brand's ink.
    filledButtonTheme: FilledButtonThemeData(
      style: theme.filledButtonTheme.style?.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Color(0xF2FFFFFF)),
        foregroundColor: WidgetStatePropertyAll(AppColors.primary),
        overlayColor: WidgetStatePropertyAll(AppColors.primary.withValues(alpha: 0.08)),
      ),
    ),
  );
}

/// The window a screen stands in, when that is wider than the screen itself:
/// beside the rail, the picture goes on where the rail's part of it ends.
class SceneWindow extends InheritedWidget {
  const SceneWindow({super.key, required this.left, required this.width, required super.child});
  final double left;
  final double width;

  static SceneWindow? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SceneWindow>();

  @override
  bool updateShouldNotify(SceneWindow old) => old.left != left || old.width != width;
}

/// A slim piece of a place behind a title, quiet where the words stand, with
/// a soft lower edge.
class SceneStrip extends ConsumerWidget {
  const SceneStrip({
    super.key,
    required this.place,
    required this.edge,
    this.buttons = 0,
    this.hang = true,
    this.words = true,
  });

  final Place place;

  /// What the lower edge runs into.
  final Color edge;

  /// The room buttons take at the right end.
  final double buttons;

  /// Hangs a little over the page below, where every page has its margin:
  /// more picture without taking room from the page.
  final bool hang;

  /// Whether a title stands at the left; without one it is all quiet.
  final bool words;

  static const overhang = 9.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = SceneWindow.maybeOf(context);
    final wide = context.usesRail;
    final frame = wide ? SceneSpec.bar : SceneSpec.phoneBar;
    final light = ref.watch(sceneLightProvider);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: hang ? -overhang : 0,
        child: Stack(fit: StackFit.expand, children: [
          Scenery(place: place, frame: frame, left: window?.left ?? 0, width: window?.width, still: !words),
          RepaintBoundary(
            child: CustomPaint(
              painter: _Quiet(
                color: light.tint(place.words),
                wide: wide,
                words: words,
                buttons: buttons,
                edge: edge,
                left: window?.left ?? 0,
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// Lays the sky's own colour over the picture where words stand, and gives
/// it a soft lower edge.
class _Quiet extends CustomPainter {
  const _Quiet({
    required this.color,
    required this.wide,
    required this.words,
    required this.buttons,
    required this.edge,
    required this.left,
  });
  final Color color;
  final bool wide;
  final bool words;
  final double buttons;
  final Color edge;
  final double left;

  static const _strength = 0.92;

  @override
  void paint(Canvas canvas, Size size) {
    // Even where the words are, then fading out towards the open picture.
    void veil(Rect rect, {required bool fromRight, required double even}) => canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: fromRight ? Alignment.centerRight : Alignment.centerLeft,
              end: fromRight ? Alignment.centerLeft : Alignment.centerRight,
              colors: [for (final a in const [1.0, 1.0, 0.5, 0.0]) color.withValues(alpha: _strength * a)],
              stops: [0, even, even + (1 - even) * 0.5, 1],
            ).createShader(rect),
        );
    if (!words) {
      canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: _strength));
    } else if (wide) {
      veil(Rect.fromLTWH(0, 0, math.min(380, size.width * 0.42), size.height), fromRight: false, even: 0.3);
      if (buttons > 0) {
        final room = math.min(buttons + 140, size.width * 0.58);
        veil(Rect.fromLTWH(size.width - room, 0, room, size.height), fromRight: true, even: math.max(0, 1 - 140 / room));
      }
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.3));
    }
    final path = Path()..moveTo(0, size.height + 1);
    final depth = wide ? 2.6 : 3.4, length = wide ? 420.0 : size.width * 0.92;
    for (var x = 0.0; x <= size.width + 6; x += 6) {
      path.lineTo(x, size.height - depth - depth * math.sin((x + left) / length * 2 * math.pi + 0.8));
    }
    canvas.drawPath(path..lineTo(size.width + 6, size.height + 1)..close(), Paint()..color = edge);
  }

  @override
  bool shouldRepaint(_Quiet old) =>
      old.color != color ||
      old.wide != wide ||
      old.words != words ||
      old.buttons != buttons ||
      old.edge != edge ||
      old.left != left;
}
