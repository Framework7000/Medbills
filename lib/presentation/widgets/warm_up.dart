import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/services/sky.dart';
import '../scenery/art.dart';
import '../scenery/light.dart';
import '../scenery/places.dart';
import '../scenery/scenery.dart' show SceneClock;
import '../theme.dart';
import 'common.dart';

/// Skia, which draws the app on Windows, works out how to draw each new kind
/// of thing the first time it is wanted, and the first dialog, the first bill
/// saved and the first look at Settings came with a jolt. So all of that is
/// drawn once behind the scenes: the everyday things as soon as the app is
/// up; the places, which only Settings shows, when the shop is quiet, and
/// bit by bit.
class WarmUp {
  WarmUp._();
  static final instance = WarmUp._();

  /// Impeller has everything ready beforehand.
  static bool get needed =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) &&
      !ui.ImageFilter.isShaderFilterSupported;

  bool _started = false;

  void start(BuildContext context) {
    if (_started || !needed || !SceneClock.instance.isStarted) return;
    _started = true;
    unawaited(_all(View.of(context)));
  }

  Future<void> _all(ui.FlutterView view) async {
    try {
      await draw(view, const Everyday());
      for (final place in Place.values) {
        for (final bit in bitsOf(place, view.devicePixelRatio)) {
          await _quiet();
          bit();
        }
      }
    } catch (e) {
      // It only comes with a jolt then, as it always did.
      debugPrint('Not warmed up: $e');
    }
  }

  /// Until nobody has touched the app for a good while.
  static Future<void> _quiet() async {
    do {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    } while (SceneClock.instance.untouched < const Duration(seconds: 20));
  }

  /// Draws [widget] as large as a window, but not in one.
  @visibleForTesting
  static Future<void> draw(ui.FlutterView view, Widget widget, {Size size = const Size(900, 700)}) async {
    final paper = RenderRepaintBoundary();
    // The app's own: list rows find themselves through it (GlobalKey).
    final builds = WidgetsBinding.instance.buildOwner!;
    final root = RenderView(
      view: view,
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tight(size),
        physicalConstraints: BoxConstraints.tight(size * view.devicePixelRatio),
        devicePixelRatio: view.devicePixelRatio,
      ),
      child: paper,
    );
    final pipeline = PipelineOwner()..rootNode = root;
    root.prepareInitialFrame();
    final element = RenderObjectToWidgetAdapter<RenderBox>(
      container: paper,
      child: MediaQuery(
        data: MediaQueryData(size: size, devicePixelRatio: view.devicePixelRatio, disableAnimations: true),
        child: Directionality(textDirection: TextDirection.ltr, child: widget),
      ),
    ).attachToRenderTree(builds);
    try {
      pipeline
        ..flushLayout()
        ..flushCompositingBits()
        ..flushPaint();
      (await paper.toImage(pixelRatio: view.devicePixelRatio)).dispose();
    } finally {
      // Takes the widgets down again.
      RenderObjectToWidgetAdapter<RenderBox>(container: paper).attachToRenderTree(builds, element);
      builds
        ..buildScope(element)
        ..finalizeTree();
      pipeline.rootNode = null;
      root
        ..child = null
        ..dispose();
      paper.dispose();
      pipeline.dispose();
    }
  }

  /// The parts of a small picture of [place], each to be drawn by itself.
  @visibleForTesting
  static Iterable<VoidCallback> bitsOf(Place place, double dpr) {
    const size = Size(200, 104);
    final art = place.art(SceneSpec.picture(size)), light = SceneLight(Sky.at(DateTime.now()));
    void draw(void Function(Canvas canvas) part) {
      final recorder = ui.PictureRecorder();
      part(Canvas(recorder)..scale(dpr));
      final picture = recorder.endRecording();
      picture.toImageSync((size.width * dpr).ceil(), (size.height * dpr).ceil()).dispose();
      picture.dispose();
    }

    return [
      () => draw((c) => art.behind(c, light)),
      () => draw((c) => art.drift(c, light, SceneClock.firstTime)),
      () => draw((c) => art.land(c, light)),
      () => draw((c) => art.alive(c, light, SceneClock.firstTime, null)),
    ];
  }
}

/// One of everything the shop sees every day.
class Everyday extends StatelessWidget {
  const Everyday({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = buildTheme(), text = theme.textTheme;
    void press() {}
    final dialog = AlertDialog(
      title: const Text('Paracetamol 650 mg'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        InputDecorator(
          isFocused: true,
          decoration: const InputDecoration(labelText: 'Packs', suffixText: 'of 15', border: OutlineInputBorder()),
          child: Text('12', style: text.titleLarge),
        ),
        const InputDecorator(decoration: InputDecoration(hintText: 'Loose')),
        const Text('200 in stock · ₹33.60 · 0123456789'),
      ]),
      actions: [
        TextButton(onPressed: press, child: const Text('Back')),
        FilledButton(onPressed: press, child: const Text('Add to bill')),
        const FilledButton(onPressed: null, child: Text('Add to bill')),
      ],
    );
    return Theme(
      data: theme,
      child: Localizations(
        locale: const Locale('en'),
        delegates: const [DefaultMaterialLocalizations.delegate, DefaultWidgetsLocalizations.delegate],
        child: Material(
          color: AppColors.scaffold,
          child: Stack(children: [
            ListView(physics: const NeverScrollableScrollPhysics(), children: [
              // A bill that has just been saved.
              Container(
                margin: const EdgeInsets.all(Space.l),
                padding: const EdgeInsets.all(Space.l),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(colors: [AppColors.primary, AppColors.sheen]),
                  boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 4))],
                ),
                child: Row(children: [
                  const DrawnTick(size: 32, color: Colors.white),
                  Text('Collect ₹1,234.50', style: text.titleLarge?.copyWith(color: Colors.white)),
                ]),
              ),
              Card(
                child: Column(children: [
                  ListTile(
                    selected: true,
                    selectedTileColor: AppColors.primaryContainer.withValues(alpha: 0.45),
                    leading: const Icon(PhosphorIconsBold.pill),
                    title: const Text('Dolo 650'),
                    subtitle: const Text('Micro Labs · Strip of 15'),
                    trailing: Text('₹33.60', style: text.titleSmall),
                  ),
                  const Divider(),
                  Wrap(children: [
                    ChoiceChip(label: const Text('Today'), selected: true, onSelected: (_) {}),
                    ChoiceChip(label: const Text('All'), selected: false, onSelected: (_) {}),
                    OutlinedButton(onPressed: press, child: const Text('Print')),
                    FilledButton.tonal(onPressed: press, child: const Text('Scan')),
                    Switch(value: true, onChanged: (_) {}),
                    Switch(value: false, onChanged: (_) {}),
                    const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(value: 0.3)),
                    const Badge(label: Text('3'), child: Icon(PhosphorIconsBold.package)),
                  ]),
                ]),
              ),
            ]),
            // The dark behind a dialog, and a dialog, coming and there.
            const Positioned.fill(child: ColoredBox(color: Color(0x1F000000))),
            Positioned(left: 20, top: 200, width: 420, child: Opacity(opacity: 0.6, child: dialog)),
            Positioned(right: 20, top: 200, width: 420, child: dialog),
            // A message, a menu, and a press on a button.
            const Positioned(
              left: 20,
              bottom: 10,
              child: Material(elevation: 6, color: Color(0xFF333333), borderRadius: BorderRadius.all(Radius.circular(12)), child: SizedBox(width: 300, height: 48)),
            ),
            Positioned(
              right: 20,
              bottom: 10,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CustomPaint(size: const Size(160, 46), painter: _Pressed()),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Pressed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(size.center(Offset.zero), 60, Paint()..color = const Color(0x1A000000));
  @override
  bool shouldRepaint(_Pressed old) => false;
}
