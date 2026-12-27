import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart';
import 'package:nuskha_pms/presentation/widgets/motion.dart';
import 'package:nuskha_pms/presentation/widgets/wheel_glide.dart';
import 'package:nuskha_pms/state/appearance.dart';

/// Movement that costs little and is never in the way.
void main() {
  group('the mouse wheel', () {
    PointerScrollEvent notch(double dy, {PointerDeviceKind kind = PointerDeviceKind.mouse}) =>
        PointerScrollEvent(kind: kind, position: const Offset(100, 100), scrollDelta: Offset(0, dy));

    testWidgets('glides exactly as far as it used to jump', (tester) async {
      final list = ScrollController();
      addTearDown(list.dispose);
      await tester.pumpWidget(MaterialApp(
        home: ListView.builder(controller: list, itemExtent: 40, itemCount: 200, itemBuilder: (_, i) => Text('$i')),
      ));
      final wheel = WheelGlide(tester.binding.handlePointerEvent);
      expect(wheel.takes(notch(100)), isTrue);
      expect(list.offset, inInclusiveRange(25, 45), reason: 'the first part of the way at once');
      final places = [list.offset];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        places.add(list.offset);
      }
      expect(places, [...places]..sort(), reason: 'never back');
      expect(places.toSet().length, greaterThan(6), reason: 'in small steps');
      expect(places.every((p) => p == p.roundToDouble()), isTrue, reason: 'on whole pixels');
      expect(list.offset, 100);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'and then there is peace');

      // Three quick notches go three times as far.
      for (var i = 0; i < 3; i++) {
        wheel.takes(notch(100));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();
      expect(list.offset, 400);
      // The other way round it turns at once.
      wheel.takes(notch(100));
      final turned = list.offset;
      wheel.takes(notch(-100));
      await tester.pumpAndSettle();
      expect(list.offset, turned - 100);
    });

    testWidgets('stops for a click; a touchpad is left as it is', (tester) async {
      final steps = <double>[];
      final wheel = WheelGlide((e) => steps.add(e.scrollDelta.dy));
      wheel.takes(notch(100));
      await tester.pump(const Duration(milliseconds: 16));
      final before = steps.length;
      expect(wheel.takes(const PointerDownEvent()), isFalse, reason: 'the click itself goes on');
      await tester.pump(const Duration(milliseconds: 100));
      expect(steps.length, before);
      expect(wheel.takes(notch(6)), isFalse);
      expect(wheel.takes(notch(100, kind: PointerDeviceKind.trackpad)), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('a page that opens', () {
    Widget app(Widget child, {bool still = false}) => MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MediaQuery(data: MediaQueryData(size: const Size(800, 600), disableAnimations: still), child: Scaffold(body: child)),
        );

    /// How dark the darkest point of [child] is on the screen.
    Future<int> darkest(WidgetTester tester, Finder child) async {
      final at = tester.getRect(child), k = tester.view.devicePixelRatio;
      final box = Rect.fromLTRB(at.left * k, at.top * k, at.right * k, at.bottom * k);
      final image = await tester.runAsync(() async {
        final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        final picture = await layer.toImage(box);
        return (await picture.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      });
      var dark = 255;
      for (var i = 0; i < image!.lengthInBytes; i += 4) {
        final v = image.getUint8(i);
        if (v < dark) dark = v;
      }
      return dark;
    }

    Widget black(String key) => ColoredBox(key: ValueKey(key), color: Colors.black, child: const SizedBox(width: 40, height: 40));

    testWidgets('comes up in turn, can be used from the first moment and is soon at rest', (tester) async {
      var taps = 0;
      Widget rows({Object? on}) => app(Arrivals(
            on: on,
            child: Column(children: [
              for (var i = 0; i < 12; i++) Arrive(turn: i, child: GestureDetector(onTap: () => taps++, child: black('$i'))),
            ]),
          ));
      await tester.pumpWidget(rows());
      final first = await darkest(tester, find.byKey(const ValueKey('0')));
      expect(first, inInclusiveRange(60, 200), reason: 'on its way, and already to be seen');
      expect(await darkest(tester, find.byKey(const ValueKey('8'))), greaterThan(first), reason: 'its turn comes later');
      await tester.tap(find.byKey(const ValueKey('8')));
      expect(taps, 1, reason: 'but it can be clicked');
      var frames = 0;
      while (tester.binding.hasScheduledFrame && frames < 100) {
        await tester.pump(const Duration(milliseconds: 16));
        frames++;
      }
      expect(frames * 16, lessThan(330));
      expect(await darkest(tester, find.byKey(const ValueKey('0'))), 0);
      expect(await darkest(tester, find.byKey(const ValueKey('11'))), 0);

      // The same again (somebody typed): nothing moves. Another filter: it does.
      await tester.pumpWidget(rows());
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(rows(on: 'low'));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('and again when its section is opened, not while it is closed', (tester) async {
      Widget section(bool open) => app(OpenSection(open: open, child: PageBody(child: Center(child: black('page')))));
      await tester.pumpWidget(section(true));
      await tester.pumpAndSettle();
      await tester.pumpWidget(section(false));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(section(true));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(await darkest(tester, find.byKey(const ValueKey('page'))), 0);
    });

    testWidgets('is simply there where movement is unwanted', (tester) async {
      await tester.pumpWidget(app(still: true, PageBody(child: Column(children: [black('page'), const CountUpAmount(123400)]))));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(await darkest(tester, find.byKey(const ValueKey('page'))), 0);
      expect(find.textContaining('1,234'), findsOneWidget);
    });
  });

  group('the way to another page', () {
    const small = Hero(tag: 'm', child: SizedBox(key: ValueKey('small'), width: 24, height: 24));
    const large = Hero(tag: 'm', child: SizedBox(key: ValueKey('large'), width: 36, height: 36));
    Future<NavigatorState> first(WidgetTester tester) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        theme: buildThemeFor(AppPalette.green),
        home: const Scaffold(body: Align(alignment: Alignment.bottomLeft, child: small)),
      ));
      return key.currentState!;
    }

    Widget next(_) => Scaffold(
          appBar: AppBar(title: const Text('Next')),
          body: const PageBody(child: Align(alignment: Alignment.topLeft, child: large)),
        );

    testWidgets('takes no time, there and back', (tester) async {
      final pages = await first(tester);
      pages.push(MaterialPageRoute<void>(builder: next));
      await tester.pump();
      expect(find.text('Next').hitTestable(), findsOneWidget);
      await tester.pumpAndSettle();
      pages.pop();
      await tester.pump();
      await tester.pump();
      expect(find.text('Next'), findsNothing);
      expect(find.byKey(const ValueKey('small')), findsOneWidget);
    });

    testWidgets('an icon travels there and back again, and is in its place afterwards', (tester) async {
      final pages = await first(tester);
      pages.push(TravelRoute<void>(builder: next));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Next').hitTestable(), findsOneWidget, reason: 'the page does not wait for it');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('large')), findsOneWidget);
      pages.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Next'), findsNothing, reason: 'gone at once');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('small')), findsOneWidget, reason: 'no hole is left in the list');
      expect(tester.takeException(), isNull);
    });
  });
}
