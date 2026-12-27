import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/appearance.dart';
import '../theme.dart';
import 'art.dart';
import 'festive.dart';
import 'light.dart';
import 'places.dart';
import 'prints.dart';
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
///
/// Made anew each time a bar is built, it must come out equal each time (so
/// no functions in it): buttons glide to colours that differ, and that was
/// thirteen frames of the whole window for every letter typed.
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
        foregroundColor: WidgetStateProperty.fromMap({
          WidgetState.disabled: white.withValues(alpha: 0.6),
          WidgetState.any: white,
        }),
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

  /// How far a screen's picture goes on under its left edge, over the
  /// rail's: where that edge falls between two pixels no seam may show.
  double get bleed => left > 0 ? 2 : 0;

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
    final bleed = window?.bleed ?? 0;
    final wide = context.usesRail;
    final may = picturesMove(context, ref);
    final _Look look = (
      place: place,
      light: ref.watch(sceneLightProvider),
      left: (window?.left ?? 0) - bleed,
      hook: window?.left ?? 0,
      width: window?.width,
      top: MediaQuery.viewPaddingOf(context).top,
      wide: wide,
      words: words,
      buttons: buttons,
      edge: edge,
      dpr: MediaQuery.devicePixelRatioOf(context),
    );
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: -bleed,
        right: 0,
        top: 0,
        bottom: hang ? -overhang : 0,
        child: RepaintBoundary(
          child: ValueListenableBuilder(
            valueListenable: SceneClock.instance.easy,
            builder: (context, easy, _) => CustomPaint(
              size: Size.infinite,
              // Pages with a title bar are pages to work on: it moves only
              // where that is light work. The rail's end is all quiet.
              painter: _Strip(look, moves: easy && words && may),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// All that a strip looks like.
typedef _Look = ({
  Place place,
  SceneLight light,
  double left,
  double hook,
  double? width,
  double top,
  bool wide,
  bool words,
  double buttons,
  Color edge,
  double dpr,
});

/// The strip with everything on it: one print while it stands still, else a
/// few with what moves between them.
class _Strip extends CustomPainter {
  _Strip(this.look, {required this.moves}) : super(repaint: moves ? SceneClock.instance.slowly : null);
  final _Look look;
  final bool moves;

  SceneArt _art(Size size) =>
      look.place.art((look.wide ? SceneSpec.bar : SceneSpec.phoneBar)(Size(look.width ?? size.width, size.height)));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (moves) {
      canvas
        ..save()
        ..translate(-look.left, 0);
      putScene(canvas, _art(size), look.light, SceneClock.instance.time,
          shown: Offset(look.left, 0) & size, dpr: look.dpr, what: (look.place, 'strip'));
      canvas.restore();
      Prints.put(canvas, Prints.of((look, size, 'quiet'), size, look.dpr, (c) => _quiet(c, size)), Offset.zero, look.dpr);
    } else {
      Prints.put(canvas, Prints.of((look, size), size, look.dpr, (c) => _draw(c, size)), Offset.zero, look.dpr);
    }
    // Without a title it is the rail's end, which hangs up its own lights.
    if (look.place == Place.christmas && look.words) {
      canvas
        ..save()
        ..translate(0, look.top);
      FairyLights.put(canvas, size.width, left: look.left, hook: look.hook, night: look.light.night, dpr: look.dpr);
      canvas.restore();
    }
  }

  void _draw(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(-look.left, 0);
    _art(size).paint(canvas, look.light, SceneClock.firstTime);
    canvas.restore();
    _quiet(canvas, size);
  }

  static const _strength = 0.92;

  /// Lays the sky's own colour over the picture where words stand, and gives
  /// it a soft lower edge.
  void _quiet(Canvas canvas, Size size) {
    final (:wide, :words, :buttons, :edge, :left, place: _, light: _, hook: _, width: _, top: _, dpr: _) = look;
    final color = look.light.tint(look.place.words);
    // How much of the room behind a title is as quiet as can be. Snow is as
    // white as the words are.
    final even = look.place == Place.christmas ? 0.52 : 0.3;
    // Each layer goes a little over the ends of the one below it: where those
    // fall between two pixels, no line of it may stay to be seen.
    const over = 1.0, edgeOver = 2.5;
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
      canvas.drawRect((Offset.zero & size).inflate(over), Paint()..color = color.withValues(alpha: _strength));
    } else if (wide) {
      veil(Rect.fromLTRB(-over, -over, math.min(380, size.width * 0.42), size.height + over), fromRight: false, even: even);
      if (buttons > 0) {
        final room = math.min(buttons + 140, size.width * 0.58);
        veil(Rect.fromLTRB(size.width - room, -over, size.width + over, size.height + over),
            fromRight: true, even: math.max(0, 1 - 140 / room));
      }
    } else {
      canvas.drawRect((Offset.zero & size).inflate(over), Paint()..color = color.withValues(alpha: 0.3));
    }
    final path = Path()..moveTo(-edgeOver, size.height + edgeOver);
    final depth = wide ? 2.6 : 3.4, length = wide ? 420.0 : size.width * 0.92;
    for (var x = -edgeOver; ; x = math.min(x + 6, size.width + edgeOver)) {
      path.lineTo(x, size.height - depth - depth * math.sin((x + left) / length * 2 * math.pi + 0.8));
      if (x >= size.width + edgeOver) break;
    }
    canvas.drawPath(path..lineTo(size.width + edgeOver, size.height + edgeOver)..close(), Paint()..color = edge);
  }

  @override
  bool shouldRepaint(_Strip old) => old.look != look || old.moves != moves;
}
