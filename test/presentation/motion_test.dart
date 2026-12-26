import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/home_shell.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart';
import 'package:nuskha_pms/presentation/widgets/motion.dart';
import 'package:nuskha_pms/presentation/widgets/speed_guard.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Movement may never get in the way: what is gone can't be tapped, what
/// stays keeps what was typed in it, and with "remove animations" on
/// everything is simply there.
void main() {
  Future<void> show(WidgetTester tester, Widget child, {bool still = false}) => tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Scaffold(body: child),
        ),
      ));

  group('Reveal', () {
    Widget page(bool shown, {String label = 'Discount', VoidCallback? onTap}) => Column(children: [
          Reveal(show: shown, child: TextButton(onPressed: onTap ?? () {}, child: Text(label))),
          const Text('below'),
        ]);

    testWidgets('its place opens and closes softly; closing it shows what was last there', (tester) async {
      await show(tester, page(false));
      expect(find.text('Discount'), findsNothing);
      final closed = tester.getTopLeft(find.text('below')).dy;

      await show(tester, page(true));
      await tester.pump(const Duration(milliseconds: 40));
      final half = tester.getTopLeft(find.text('below')).dy;
      await tester.pumpAndSettle();
      final open = tester.getTopLeft(find.text('below')).dy;
      expect(half, allOf(greaterThan(closed), lessThan(open)));

      var taps = 0;
      await show(tester, page(false, label: 'nothing', onTap: () => taps++));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Discount'), findsOneWidget);
      expect(find.text('nothing'), findsNothing);
      await tester.tap(find.text('Discount'), warnIfMissed: false);
      expect(taps, 0);
      await tester.pumpAndSettle();
      expect(find.text('Discount'), findsNothing);
      expect(tester.getTopLeft(find.text('below')).dy, closed);
    });

    testWidgets('with "remove animations" on it is there, or gone, at once', (tester) async {
      await show(tester, page(false), still: true);
      await show(tester, page(true), still: true);
      await tester.pump();
      expect(find.text('Discount').hitTestable(), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await show(tester, page(false), still: true);
      await tester.pump();
      expect(find.text('Discount'), findsNothing);
    });
  });

  group('ClosingList', () {
    Widget list(List<String> rows) => ClosingList(rows: [
          for (final r in rows)
            Row(key: ValueKey(r), children: [
              Text(r),
              Expanded(child: TextField(key: ValueKey('field $r'))),
            ]),
        ]);

    testWidgets('a row taken away closes where it stood; the others keep what was typed', (tester) async {
      await show(tester, list(['a', 'b', 'c']));
      await tester.enterText(find.byKey(const ValueKey('field c')), 'typed');
      final top = tester.getTopLeft(find.text('b')).dy;
      final last = tester.getTopLeft(find.text('c')).dy;

      await show(tester, list(['a', 'c']));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('b'), findsOneWidget, reason: 'on its way out');
      expect(find.text('b').hitTestable(), findsNothing);
      expect(tester.getTopLeft(find.text('c')).dy, lessThan(last));
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
      expect(tester.getTopLeft(find.text('c')).dy, top);
      expect(find.text('typed'), findsOneWidget);
    });

    testWidgets('taken away and put back at once: it stays, once', (tester) async {
      await show(tester, list(['a', 'b']));
      await show(tester, list(['a']));
      await tester.pump(const Duration(milliseconds: 60));
      await show(tester, list(['a', 'b']));
      await tester.pumpAndSettle();
      expect(find.text('b').hitTestable(), findsOneWidget);
      await show(tester, list([]));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with "remove animations" on, or closed half way, nothing is left running', (tester) async {
      await show(tester, list(['a', 'b']), still: true);
      await show(tester, list(['b']), still: true);
      await tester.pump();
      expect(find.text('a'), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);

      await show(tester, list(['b']));
      await show(tester, list([]));
      await tester.pump(const Duration(milliseconds: 40));
      await show(tester, const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('SlidingOptions: the marked part glides to the one tapped', (tester) async {
    var chosen = 'cash';
    await show(
      tester,
      StatefulBuilder(
        builder: (context, setState) => SlidingOptions<String>(
          value: chosen,
          onChanged: (v) => setState(() => chosen = v),
          options: [
            for (final v in ['cash', 'upi', 'card']) SlidingOption(value: v, label: v, icon: Icons.circle, key: ValueKey(v)),
          ],
        ),
      ),
    );
    final mark = find.descendant(of: find.byType(AnimatedAlign), matching: find.byType(DecoratedBox));
    expect(tester.getCenter(mark).dx, closeTo(tester.getCenter(find.byKey(const ValueKey('cash'))).dx, 1));
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(chosen, 'card', reason: 'chosen from the first moment');
    expect(tester.getCenter(mark).dx, lessThan(tester.getCenter(find.byKey(const ValueKey('card'))).dx - 1));
    await tester.pumpAndSettle();
    expect(tester.getCenter(mark).dx, closeTo(tester.getCenter(find.byKey(const ValueKey('card'))).dx, 1));
  });

  testWidgets('Pressable settles under a finger, and comes back', (tester) async {
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    Widget button({bool enabled = true}) => Center(
        child: Pressable(enabled: enabled, child: FilledButton(onPressed: enabled ? () {} : null, child: const Text('Save'))));
    await show(tester, button());
    final finger = await tester.startGesture(tester.getCenter(find.text('Save')));
    await tester.pump();
    expect(scale(), lessThan(1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(scale(), 1);

    final right = await tester.startGesture(tester.getCenter(find.text('Save')), buttons: kSecondaryButton);
    await tester.pump();
    expect(scale(), 1);
    await right.up();
    await show(tester, button(enabled: false));
    final again = await tester.startGesture(tester.getCenter(find.text('Save')));
    await tester.pump();
    expect(scale(), 1);
    await again.up();
    await tester.pumpAndSettle();
  });

  testWidgets('SlideIn: what comes in can be read at once, and nothing in it fades', (tester) async {
    await show(tester, const Center(child: SlideIn(child: Text('Dolo 650'))));
    expect(tester.hasRunningAnimations, isTrue);
    expect(find.descendant(of: find.byType(SlideIn), matching: find.byType(Opacity)), findsNothing);
    expect(find.text('Dolo 650').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.hasRunningAnimations, isFalse, reason: 'short');
    await show(tester, const SizedBox());
    await show(tester, const Center(child: SlideIn(child: Text('Dolo 650'))), still: true);
    expect(tester.hasRunningAnimations, isFalse);
  });

  group('SpeedGuard', () {
    final guard = SpeedGuard.instance;
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(guard.forget);
    var at = 0;
    void frames(int n, {required int ms, int apart = 33}) {
      for (var i = 0; i < n; i++) {
        guard.drew(at += apart * 1000, const Duration(milliseconds: 3), Duration(milliseconds: ms));
      }
    }

    test('a quick device keeps its movement, whatever one page takes', () {
      frames(200, ms: 9);
      frames(20, ms: 300); // pages that open, now and then
      frames(200, ms: 9);
      expect(guard.slow.value, isFalse);
      frames(300, ms: 60, apart: 500); // single frames: a clock, a cursor
      expect(guard.slow.value, isFalse);
    });

    test('a slow one is spared it, now and the next time', () async {
      frames(60, ms: 40);
      expect(guard.slow.value, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect((await SharedPreferences.getInstance()).getInt('device.slow'), 1);
    });
  });

  testWidgets('on a slow device pages and rows are simply there', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(SpeedGuard.instance.forget);
    SpeedGuard.instance.slow.value = true;
    await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
    await tester.pumpAndSettle();
    expect(reduceMotion(tester.element(find.byType(HomeShell))), isTrue);
  });
}
