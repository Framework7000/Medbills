import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/services/sky.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/billing/billing_screen.dart';
import 'package:nuskha_pms/presentation/scenery/art.dart';
import 'package:nuskha_pms/presentation/scenery/festive.dart';
import 'package:nuskha_pms/presentation/scenery/friends.dart';
import 'package:nuskha_pms/presentation/scenery/light.dart';
import 'package:nuskha_pms/presentation/scenery/places.dart';
import 'package:nuskha_pms/presentation/scenery/prints.dart';
import 'package:nuskha_pms/presentation/scenery/scene_page.dart';
import 'package:nuskha_pms/presentation/scenery/scenery.dart';
import 'package:nuskha_pms/presentation/scenery/top_bar.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart' show SectionHeader;
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The light over the shop at an hour of its own day.
SceneLight at(int hour, [int minute = 0]) =>
    SceneLight(Sky.at(DateTime.utc(2026, 12, 23, hour, minute).subtract(const Duration(hours: 5, minutes: 30))));

/// How well white words can be read in [area]: the contrast that all but the
/// brightest few specks (a star, a bubble) reach.
double contrast(ByteData pixels, int width, Rect area) {
  double line(int v) {
    final c = v / 255;
    return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final found = <double>[];
  for (var y = area.top.round(); y < area.bottom; y += 2) {
    for (var x = area.left.round(); x < area.right; x += 3) {
      final i = (y * width + x) * 4;
      final l = 0.2126 * line(pixels.getUint8(i)) + 0.7152 * line(pixels.getUint8(i + 1)) + 0.0722 * line(pixels.getUint8(i + 2));
      found.add(1.05 / (l + 0.05));
    }
  }
  found.sort();
  return found[(found.length * 0.03).floor()];
}

void main() {
  tearDown(() => buildThemeFor(AppPalette.values.first));

  group('white words can be read over every place, at every hour', () {
    Future<ByteData> drawn(Size size, void Function(Canvas canvas) draw) async {
      final recorder = ui.PictureRecorder();
      draw(Canvas(recorder));
      final image = await recorder.endRecording().toImage(size.width.round(), size.height.round());
      final data = await image.toByteData();
      image.dispose();
      return data!;
    }

    for (final place in Place.values) {
      testWidgets('the land of ${place.name} keeps to its own part of the picture', (tester) async {
        // It is printed by itself, from there on down.
        await tester.runAsync(() async {
          for (final spec in [
            SceneSpec.page(const Size(1366, 768), left: 89, right: 1005, words: 238),
            SceneSpec.page(const Size(412, 780), words: 272),
            SceneSpec.page(const Size(900, 600), left: 89, right: 540, words: 238),
            SceneSpec.page(const Size(1920, 1080), left: 89, right: 1560, words: 238),
          ]) {
            final art = place.art(spec), width = spec.size.width.round();
            for (final hour in const [1, 12]) {
              final pixels = await drawn(spec.size, (c) => art.land(c, at(hour)));
              final above = (art.landTop.floor() - 1) * width * 4;
              for (var i = 3; i < above; i += 4) {
                if (pixels.getUint8(i) != 0) fail('${spec.size} at $hour: something at ${(i ~/ 4) ~/ width}, above ${art.landTop}');
              }
            }
          }
        });
      });

      testWidgets('a whole page in ${place.name}', (tester) async {
        await tester.runAsync(() async {
          for (final (size, spec, areas) in [
            (
              const Size(1366, 768),
              SceneSpec.page(const Size(1366, 768), left: 89, right: 1005, words: 238),
              const {
                'title': Rect.fromLTRB(100, 14, 280, 42),
                'buttons': Rect.fromLTRB(700, 14, 1350, 42),
                'on hold': Rect.fromLTRB(100, 132, 200, 160),
                'words': Rect.fromLTRB(420, 150, 680, 236),
              }
            ),
            (
              const Size(412, 780),
              SceneSpec.page(const Size(412, 780), words: 272),
              const {
                'title': Rect.fromLTRB(16, 48, 200, 76),
                'buttons': Rect.fromLTRB(210, 48, 400, 76),
                'words': Rect.fromLTRB(80, 186, 330, 270),
              }
            ),
          ]) {
            for (var hour = 0; hour < 24; hour++) {
              for (final minute in hour == 6 || hour == 7 || hour == 17 || hour == 16 ? const [0, 30] : const [0]) {
                final light = at(hour, minute);
                final pixels = await drawn(size, (c) => place.art(spec).paint(c, light, 40.0 + hour * 31));
                areas.forEach((name, area) => expect(contrast(pixels, size.width.round(), area), greaterThan(4.5),
                    reason: '$name at $hour:$minute, ${size.width.round()} wide'));
              }
            }
          }
        });
      });

      testWidgets('the bar over a page in ${place.name}', (tester) async {
        addTearDown(tester.view.reset);
        tester.view.devicePixelRatio = 1;
        for (final (size, bar, areas) in [
          (const Size(1366, 200), 56.0, const {'title': Rect.fromLTRB(16, 14, 220, 42), 'buttons': Rect.fromLTRB(1050, 14, 1350, 42)}),
          (const Size(412, 200), 90.0, const {'title': Rect.fromLTRB(16, 48, 200, 72), 'buttons': Rect.fromLTRB(250, 48, 400, 72)}),
        ]) {
          tester.view.physicalSize = size;
          final key = GlobalKey();
          for (var hour = 0; hour < 24; hour += 1) {
            await tester.pumpWidget(ProviderScope(
              key: ValueKey('$size $hour'),
              overrides: [
                sceneLightProvider.overrideWithValue(at(hour)),
                placeProvider.overrideWithValue(place),
              ],
              child: MaterialApp(
                home: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: key,
                    child: SizedBox(
                      width: size.width,
                      height: bar,
                      child: SceneStrip(place: place, buttons: 300, edge: Colors.white),
                    ),
                  ),
                ),
              ),
            ));
            final pixels = await tester.runAsync(() async {
              final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
              return image.toByteData();
            });
            areas.forEach((name, area) => expect(contrast(pixels!, size.width.round(), area), greaterThan(3.8),
                reason: '$name at $hour, ${size.width.round()} wide'));
          }
        }
      });
    }
  });

  group('the picture moves', () {
    Widget page({bool visible = true, bool still = false, bool motion = true}) => ProviderScope(
          key: ValueKey('$visible $still $motion'),
          overrides: [
            sceneLightProvider.overrideWithValue(at(11)),
            appearanceProvider.overrideWith((ref) => AppearanceNotifier(Appearance(motion: motion))),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: Visibility(visible: visible, maintainState: true, child: const Scenery(place: Place.ocean, moves: true)),
            ),
          ),
        );
    final clock = SceneClock.instance;

    testWidgets('only once the app has started it, never by itself', (tester) async {
      await tester.pumpWidget(page());
      expect(clock.isMoving, isFalse);
      clock.start();
      expect(clock.isMoving, isFalse, reason: 'the app has enough to do while it opens');
      await tester.pump(SceneClock.quiet);
      expect(clock.isMoving, isTrue);
      final before = clock.time;
      await tester.pump(const Duration(seconds: 3));
      expect(clock.time - before, closeTo(3, 0.1));
      clock.stop();
      expect(clock.isMoving, isFalse);
    });

    testWidgets('not when it is switched off, unwanted or not to be seen', (tester) async {
      clock.start();
      await tester.pump(SceneClock.quiet);
      await tester.pumpWidget(page(motion: false));
      expect(clock.isMoving, isFalse, reason: 'switched off in Settings');
      await tester.pumpWidget(page(still: true));
      expect(clock.isMoving, isFalse, reason: '"remove animations" is on');
      await tester.pumpWidget(page(visible: false));
      expect(clock.isMoving, isFalse, reason: 'another section is open');
      await tester.pumpWidget(page());
      expect(clock.isMoving, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(clock.isMoving, isFalse, reason: 'no picture on the screen');
      clock.stop();
    });

    testWidgets('and stands still as soon as somebody works', (tester) async {
      clock.start();
      await tester.pumpWidget(page());
      await tester.pump(SceneClock.quiet);
      for (final work in <Future<void> Function()>[
        () => tester.tap(find.byType(Scenery), warnIfMissed: false),
        () async => tester.binding.handlePointerEvent(const PointerScrollEvent(position: Offset(50, 50), scrollDelta: Offset(0, 40))),
        () => tester.sendKeyEvent(LogicalKeyboardKey.keyD),
      ]) {
        expect(clock.isMoving, isTrue);
        await work();
        expect(clock.isMoving, isFalse, reason: 'at once');
        await tester.pump(SceneClock.quiet - const Duration(milliseconds: 200));
        expect(clock.isMoving, isFalse, reason: 'and for a while');
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(clock.isMoving, isTrue);
      // Whoever lives there is called: that is no work.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      clock.play();
      expect(clock.isMoving, isTrue);
      clock.stop();
    });

    testWidgets('but goes on where it is light work', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      clock.start();
      await tester.pumpWidget(page());
      await tester.pump(SceneClock.quiet);
      final usual = clock.step;
      void frames(int ms) {
        for (var i = 0; i < 24; i++) {
          clock.drew(Duration(milliseconds: ms));
        }
      }

      frames(9);
      expect(clock.easy.value, isFalse, reason: 'not light enough to go on while somebody types');
      frames(4);
      expect(clock.easy.value, isTrue);
      expect(clock.step, lessThan(usual), reason: 'and smoother, at a counter');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      expect(clock.isMoving, isTrue);
      // The strips behind titles go at half the pace.
      var whole = 0, half = 0;
      void count() => whole++;
      void countHalf() => half++;
      clock.addListener(count);
      clock.slowly.addListener(countHalf);
      await tester.pump(clock.step * 40);
      expect(whole, 40);
      expect(half, 20);
      clock.removeListener(count);
      clock.slowly.removeListener(countHalf);
      // It has become heavy: work comes first again.
      frames(11);
      expect(clock.easy.value, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      expect(clock.isMoving, isFalse);
      clock.stop();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('and rests when nobody has touched the app for a while', (tester) async {
      clock.start();
      await tester.pumpWidget(page());
      await tester.pump(SceneClock.quiet);
      await tester.pump(SceneClock.rest + const Duration(seconds: 1));
      expect(clock.isMoving, isFalse);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(const Offset(60, 60));
      expect(clock.isMoving, isTrue, reason: 'somebody is back');
      await mouse.removePointer();
      clock.stop();
    });

    testWidgets('calmer on a slow machine, and in the end not at all', (tester) async {
      clock.start();
      await tester.pumpWidget(page());
      await tester.pump(SceneClock.quiet);
      final usual = clock.step;
      void frames(int ms) {
        for (var i = 0; i < 60; i++) {
          clock.drew(Duration(milliseconds: ms));
        }
      }

      frames(5);
      expect(clock.step, usual);
      frames(18);
      expect(clock.isMoving, isFalse, reason: 'twice too slow, even when calmer');
      expect(clock.step, greaterThan(usual));
      clock.stop();

      clock.start();
      await tester.pump(SceneClock.quiet);
      expect(clock.isMoving, isTrue);
      for (var i = 0; i < 24; i++) {
        clock.drew(const Duration(milliseconds: 60));
      }
      expect(clock.isMoving, isFalse, reason: 'far too slow: not even calmly');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pump(SceneClock.quiet * 2);
      expect(clock.isMoving, isFalse, reason: 'and not again');
      clock.stop();
    });
  });

  testWidgets('a picture that moves is put together from what is already printed', (tester) async {
    for (final place in Place.values) {
      for (final hour in const [2, 7, 13, 20]) {
        final light = at(hour);
        for (final spec in [
          SceneSpec.page(const Size(1366, 768), left: 88, words: 270),
          SceneSpec.bar(const Size(1366, 65)),
        ]) {
          final art = place.art(spec), shown = Offset.zero & spec.size;
          void draw(double t, double covered) {
            final recorder = ui.PictureRecorder();
            art.covered = covered;
            putScene(Canvas(recorder), art, light, t, shown: shown, dpr: 1.25, what: 'test');
            recorder.endRecording().dispose();
          }

          draw(40, 0);
          final made = Prints.made;
          for (var i = 1; i < 60; i++) {
            draw(40 + i * 0.37, 270 + i * 3.7); // a bill grows meanwhile
          }
          expect(Prints.made, made, reason: '${place.name} at $hour');
        }
      }
    }
    Prints.clear();
  });

  Future<ProviderContainer> open(WidgetTester tester, Size size, Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  group('the end of the picture over the rail', () {
    for (final text in const ['normal', 'extraLarge']) {
      testWidgets('goes on in the screen beside it, however wide the rail is ($text text)', (tester) async {
        final hour = StateProvider<int>((_) => 0);
        final key = GlobalKey();
        for (final palette in AppPalette.values.where((p) => p.place != null)) {
          SharedPreferences.setMockInitialValues({'appearance.palette': palette.name, 'appearance.textSize': text});
          tester.view.physicalSize = const Size(1366, 768);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(RepaintBoundary(
            key: key,
            child: ProviderScope(
              key: ValueKey(palette),
              overrides: [sceneLightProvider.overrideWith((ref) => at(ref.watch(hour)))],
              child: const MedBillsApp(),
            ),
          ));
          await tester.pumpAndSettle();
          final app = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
          final edge = tester.getRect(find.byType(BillingScreen)).left;
          for (final h in const [1, 7, 12, 17, 21]) {
            app.read(hour.notifier).state = h;
            await tester.pumpAndSettle();
            final pixels = await tester.runAsync(() async {
              final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
              return image.toByteData();
            });
            // The colour just before the edge and just after it, row by row.
            int step(int y) {
              int at(double x, int channel) => pixels!.getUint8((y * 1366 + x.round()) * 4 + channel);
              return [for (var c = 0; c < 3; c++) (at(edge - 5, c) - at(edge + 3, c)).abs()].reduce(math.max);
            }

            final steps = [for (var y = 26; y < 54; y++) step(y)]..sort();
            expect(steps[21], lessThanOrEqualTo(3), reason: '${palette.name} at $h');
          }
          if (palette == AppPalette.christmas) {
            final lights = tester.widgetList<FairyLights>(find.byType(FairyLights));
            expect(lights, hasLength(2));
            expect({for (final piece in lights) piece.hook}, {edge}, reason: 'one string of lights, hung up where the two meet');
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('those who live in a place', () {
    const places = [Offset(50, 300), Offset(200, 340), Offset(400, 310)];

    test('rest at their places, come when called, and go on afterwards', () {
      final friend = Friend(math.Random(3));
      Offset live(double t) => friend.live(t, places, pace: 100, stay: 6);
      expect(places, contains(live(0)));
      friend.come(const Offset(300, 200), 1);
      expect(friend.moves(1.2), isTrue);
      var last = live(1);
      var there = 1.0;
      for (var t = 1.05; t < 6; t += 0.05) {
        final now = live(t);
        expect((now - last).distance, lessThan(14), reason: 'it never jumps');
        last = now;
        there = t;
        if (!friend.moves(t)) break;
      }
      expect(last, const Offset(300, 200));
      expect(friend.pleased(there + 0.5), isNotNull);
      for (var t = there; t < 30; t += 0.1) {
        last = live(t);
      }
      expect(last.dy, greaterThanOrEqualTo(200));
      expect(places.any((p) => (p - friend.goal).distance < 1), isTrue, reason: 'back among its own places');
    });

    test('leave a place that something else covers', () {
      final friend = Friend(math.Random(1));
      for (var t = 0.0; t < 40; t += 0.1) {
        friend.live(t, places, pace: 100, stay: 6, below: t > 20 ? 330 : 0);
      }
      expect(friend.goal, places[1]);
    });

    for (final place in const ['forest', 'sea', 'reef', 'space', 'christmas']) {
      testWidgets('answer a click on the open picture ($place)', (tester) async {
        final clock = SceneClock.instance;
        final app = await open(tester, const Size(1366, 768), {'appearance.palette': place});
        final friends = tester.widgetList<Scenery>(find.byType(Scenery)).firstWhere((s) => s.friends != null).friends!;
        Future<void> pass(double seconds) async {
          for (var i = 0; i < seconds * 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        clock.start();
        await pass(5);
        // Into the sky, then on the ground: they come to the very spot,
        // however wide the rail is.
        await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Billing')));
        await pass(1);
        await tester.tapAt(const Offset(480, 430));
        await pass(0.3);
        expect((friends.air.goal - const Offset(480, 430)).distance, lessThan(1));
        await pass(9);
        await tester.tapAt(const Offset(700, 745));
        await pass(0.3);
        expect(friends.ground.goal.dx, closeTo(700, 1));
        await pass(9);

        // Buttons, fields and medicines keep their clicks to themselves.
        final stock = app.read(stockIndexProvider).value!.values.where((s) => s.sellableUnits > 40).take(5).toList();
        for (final s in stock) {
          app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
        }
        await pass(1);
        await pass(12);
        await tester.tap(find.byTooltip('Remove line').first);
        await pass(0.4);
        expect(app.read(cartProvider).lines, hasLength(4));
        await tester.tap(find.text('UPI'));
        await pass(0.4);
        expect(app.read(cartProvider).paymentMode.name, 'upi');
        expect(math.min(friends.air.sinceCalled(clock.time), friends.ground.sinceCalled(clock.time)), greaterThan(1));
        expect(tester.takeException(), isNull);
        clock.stop();
      });
    }

    test('Christmas and the new year are wished on their days only', () {
      expect(wishFor(DateTime(2026, 12, 23)), isNull);
      for (final day in const [24, 25, 26]) {
        expect(wishFor(DateTime(2026, 12, day, 22)), 'Merry Christmas');
      }
      expect(wishFor(DateTime(2026, 12, 27)), isNull);
      expect(wishFor(DateTime(2026, 12, 31)), 'Happy New Year');
      expect(wishFor(DateTime(2027, 1, 1)), 'Happy New Year');
      expect(wishFor(DateTime(2027, 1, 3)), isNull);
    });

    testWidgets('Christmas brings lights, snow and a hat, and takes them along again', (tester) async {
      final app = await open(tester, const Size(1366, 768), {'appearance.palette': 'christmas'});
      final hat = find.descendant(of: find.byType(ShopSign), matching: find.byType(Positioned));
      expect(find.byType(FairyLights), findsWidgets);
      expect(hat, findsOneWidget);
      app.read(appearanceProvider.notifier).setPalette(AppPalette.forest);
      await tester.pumpAndSettle();
      expect(find.byType(FairyLights), findsNothing);
      expect(hat, findsNothing);
      expect(find.byType(ShopSign), findsOneWidget);
      expect(find.textContaining('Merry Christmas'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('are pleased when a bill is done', (tester) async {
      final app = await open(tester, const Size(1366, 768), {'appearance.palette': 'forest'});
      final s = app.read(stockIndexProvider).value!.values.firstWhere(
          (s) => s.sellableUnits > 20 && s.medicine.scheduleType.isSellable && !s.medicine.scheduleType.requiresRegisterEntry);
      app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pumpAndSettle();
      }
      expect(find.text('Sale complete'), findsOneWidget);
      expect(app.read(cheerProvider), 0);
      await tester.tap(find.byKey(const ValueKey('next-bill')));
      await tester.pumpAndSettle();
      expect(app.read(cheerProvider), 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('the theme', () {
    testWidgets('a colour chosen before stays as it was; a new device opens in the forest', (tester) async {
      var app = await open(tester, const Size(1366, 768), {'appearance.palette': 'maroon'});
      expect(app.read(placeProvider), isNull);
      expect(AppColors.primary, AppPalette.maroon.primary);
      expect(find.byType(Scenery), findsNothing);
      expect(find.text('New bill'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      app = await open(tester, const Size(1366, 768), {});
      expect(app.read(placeProvider), Place.forest);
      expect(find.byType(Scenery), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(412, 915), Size(1366, 768)]) {
      testWidgets('changes in place: the same page, the same words typed (${size.width.round()} wide)', (tester) async {
        await open(tester, size, {});
        final phone = size.width < 600;
        Finder nav(String label) =>
            find.descendant(of: find.byType(phone ? NavigationBar : NavigationRail), matching: find.text(label));
        await tester.tap(nav('Billing'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Medicine, generic or barcode'), 'allegra');
        await tester.pumpAndSettle();
        if (phone) {
          await tester.tap(nav('More'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(ListTile, 'Settings'));
        } else {
          await tester.tap(nav('Settings'));
        }
        await tester.pumpAndSettle();
        final space = find.byKey(const ValueKey('palette-space'));
        await tester.ensureVisible(space);
        await tester.pumpAndSettle();
        final where = tester.getTopLeft(space);
        await tester.tap(space);
        await tester.pumpAndSettle();
        expect(AppColors.primary, AppPalette.space.primary);
        expect(tester.getTopLeft(space), where, reason: 'the page is open where it was');
        // Everything has the new colour, also what reads it directly.
        final icon = find.descendant(
            of: find.byType(SectionHeader, skipOffstage: false).first,
            matching: find.byType(Icon, skipOffstage: false),
            skipOffstage: false);
        expect(tester.widget<Icon>(icon).color, AppPalette.space.primary);

        await tester.tap(find.byKey(const ValueKey('palette-teal')));
        await tester.pumpAndSettle();
        expect(AppColors.primary, AppPalette.teal.primary);
        if (phone) {
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
        await tester.tap(nav('Billing'));
        await tester.pumpAndSettle();
        expect(find.text('allegra'), findsOneWidget, reason: 'what was typed is still there');
        expect(find.byType(Scenery), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('in a place the medicines come over the picture, and what hangs in the sky goes below them', (tester) async {
      final app = await open(tester, const Size(1366, 768), {'appearance.palette': 'sea'});
      Scenery behind() => tester
          .widgetList<Scenery>(find.byType(Scenery))
          .firstWhere((s) => s.friends != null && s.width == 1366);
      expect(find.text('New bill'), findsOneWidget);
      expect(behind().busy, isFalse);
      final words = behind().covered;
      final stock = app.read(stockIndexProvider).value!.values.where((s) => s.sellableUnits > 0).take(4).toList();
      for (final s in stock) {
        app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
      }
      await tester.pumpAndSettle();
      expect(find.text('New bill'), findsNothing);
      expect(behind().busy, isTrue, reason: 'there is a bill to make');
      expect(behind().covered, greaterThan(words), reason: 'the sun stands below it');
      app.read(cartProvider.notifier).clear();
      await tester.pumpAndSettle();
      expect(behind().busy, isFalse);
      expect(behind().covered, words);
      await tester.enterText(find.byType(TextField).first, 'a');
      await tester.pumpAndSettle();
      expect(behind().busy, isTrue, reason: 'somebody searches');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a letter typed is one picture on the screen, in a place as in a plain colour', (tester) async {
      for (final palette in [AppPalette.green, ...AppPalette.values.where((p) => p.place != null)]) {
        await open(tester, const Size(1366, 768), {'appearance.palette': palette.name});
        final field = tester.state<EditableTextState>(find.byType(EditableText).first);
        for (final words in ['a', 'al', 'all', 'alle']) {
          field.userUpdateTextEditingValue(
              TextEditingValue(text: words, selection: TextSelection.collapsed(offset: words.length)), SelectionChangedCause.keyboard);
          await tester.pump();
          var more = 0;
          while (tester.binding.hasScheduledFrame && more < 30) {
            await tester.pump(const Duration(milliseconds: 16));
            more++;
          }
          expect(more, lessThan(3), reason: '"$words" in ${palette.label}');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the keyboard comes up over the picture and does not push it', (tester) async {
      await open(tester, const Size(412, 915), {'appearance.palette': 'reef'});
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Billing')));
      await tester.pumpAndSettle();
      Size picture() => tester.getSize(find.byWidgetPredicate((w) => w is Scenery && w.friends != null).first);
      final before = picture();
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(picture(), before);
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(picture(), before);
    });

    testWidgets('search results and the list over the picture fit small and large-text screens', (tester) async {
      for (final (size, text) in const [(Size(360, 640), 'extraLarge'), (Size(915, 412), 'normal'), (Size(700, 900), 'large')]) {
        final app = await open(tester, size, {'appearance.palette': 'space', 'appearance.textSize': text});
        final rail = find.byType(NavigationRail);
        await tester.tap(find.descendant(of: rail.evaluate().isEmpty ? find.byType(NavigationBar) : rail, matching: find.text('Billing')));
        await tester.pumpAndSettle();
        expect(find.text('New bill'), findsOneWidget, reason: '$size');
        final search = find.byType(TextField).first;
        await tester.enterText(search, 'a');
        await tester.pumpAndSettle();
        expect(find.byType(ListTile), findsWidgets);
        // A row that is lit up stays inside the round corners of the sheet.
        await tester.enterText(search, 'amlong');
        await tester.pumpAndSettle();
        expect(find.byType(ListTile), findsOneWidget);
        expect((tester.widget<ListTile>(find.byType(ListTile)).shape! as RoundedRectangleBorder).borderRadius, BorderRadius.circular(11));
        await tester.enterText(search, 'no such thing');
        await tester.pumpAndSettle();
        expect(find.textContaining('No medicine matches'), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        for (final s in app.read(stockIndexProvider).value!.values.where((s) => s.sellableUnits > 0).take(9)) {
          app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
