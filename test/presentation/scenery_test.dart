import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/services/sky.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/scenery/art.dart';
import 'package:nuskha_pms/presentation/scenery/light.dart';
import 'package:nuskha_pms/presentation/scenery/places.dart';
import 'package:nuskha_pms/presentation/scenery/scenery.dart';
import 'package:nuskha_pms/presentation/scenery/top_bar.dart';
import 'package:nuskha_pms/presentation/theme.dart';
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
              child: Visibility(visible: visible, maintainState: true, child: const Scenery(place: Place.ocean)),
            ),
          ),
        );
    final clock = SceneClock.instance;

    testWidgets('only once the app has started it, never by itself', (tester) async {
      await tester.pumpWidget(page());
      expect(clock.isMoving, isFalse);
      clock.start();
      expect(clock.isMoving, isTrue);
      final before = clock.time;
      await tester.pump(const Duration(seconds: 3));
      expect(clock.time - before, closeTo(3, 0.1));
      clock.stop();
      expect(clock.isMoving, isFalse);
    });

    testWidgets('not when it is switched off, unwanted or not to be seen', (tester) async {
      clock.start();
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

    testWidgets('and rests when nobody has touched the app for a while', (tester) async {
      clock.start();
      await tester.pumpWidget(page());
      await tester.pump(SceneClock.rest + const Duration(seconds: 1));
      expect(clock.isMoving, isFalse);
      await tester.tap(find.byType(Scenery), warnIfMissed: false);
      expect(clock.isMoving, isTrue, reason: 'a touch wakes it');
      clock.stop();
    });

    testWidgets('calmer on a slow machine, and in the end not at all', (tester) async {
      clock.start();
      await tester.pumpWidget(page());
      final usual = clock.step;
      void frames(int ms) {
        for (var i = 0; i < 60; i++) {
          clock.drew(Duration(milliseconds: ms));
        }
      }

      frames(5);
      expect(clock.step, usual);
      frames(40);
      expect(clock.step, greaterThan(usual));
      expect(clock.isMoving, isTrue);
      frames(40);
      expect(clock.isMoving, isFalse);
      clock.stop();
    });
  });

  group('the theme', () {
    Future<ProviderContainer> open(WidgetTester tester, Size size, Map<String, Object> saved) async {
      SharedPreferences.setMockInitialValues(saved);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    }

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
        final heading = find.ancestor(
            of: find.text('Appearance', skipOffstage: false), matching: find.byType(Row, skipOffstage: false));
        final icon = find.descendant(of: heading.first, matching: find.byType(Icon, skipOffstage: false), skipOffstage: false);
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

    testWidgets('in a place the medicines come over the picture, which stays', (tester) async {
      final app = await open(tester, const Size(1366, 768), {'appearance.palette': 'sea'});
      Scenery behind() => tester
          .widgetList<Scenery>(find.byType(Scenery))
          .firstWhere((s) => !s.still && s.width == 1366);
      expect(find.text('New bill'), findsOneWidget);
      final open0 = behind().covered;
      final stock = app.read(stockIndexProvider).value!.values.where((s) => s.sellableUnits > 0).take(4).toList();
      for (final s in stock) {
        app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
      }
      await tester.pumpAndSettle();
      expect(find.text('New bill'), findsNothing);
      expect(behind().covered, greaterThan(open0), reason: 'the sun keeps below the medicines');
      app.read(cartProvider.notifier).clear();
      await tester.pumpAndSettle();
      expect(behind().covered, open0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the keyboard comes up over the picture and does not push it', (tester) async {
      await open(tester, const Size(412, 915), {'appearance.palette': 'reef'});
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Billing')));
      await tester.pumpAndSettle();
      Size picture() => tester.getSize(find.byWidgetPredicate((w) => w is Scenery && w.covered > 0).first);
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
