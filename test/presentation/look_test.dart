import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/presentation/widgets/charts.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart';
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    // The test font is twice as wide as the app's: use the real one.
    final poppins = FontLoader('Poppins');
    for (final weight in ['Regular', 'Medium']) {
      poppins.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$weight.ttf').readAsBytesSync())));
    }
    await poppins.load();
  });

  test('screen titles have a size of their own in every colour theme', () {
    for (final palette in AppPalette.values) {
      expect(buildThemeFor(palette).appBarTheme.titleTextStyle?.fontSize, 19, reason: '$palette');
    }
    buildThemeFor(AppPalette.values.first);
  });

  testWidgets('on a small phone a medicine on the bill shows its whole name, strength included', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    final stock = container.read(stockIndexProvider).value!.values.firstWhere((s) => s.medicine.name == 'Allegra 120mg Tablet');
    container.read(cartProvider.notifier).addMedicine(stock.medicine, stock.batches, stock.medicine.unitsPerPack);
    await tester.pumpAndSettle();
    final name = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('Allegra 120mg Tablet'), matching: find.byType(RichText)));
    expect(name.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with "remove animations" on, nothing moves', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: ListView(children: const [
            FadeSlideIn(child: Text('row')),
            DrawnTick(size: 32, color: Colors.black),
            CountUpAmount(12345),
            SizedBox(
              height: 300,
              child: DonutChart(centerLabel: 'net', slices: [ChartSlice('Cash', 100, ChartColors.cash)]),
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('₹123.45'), findsOneWidget);
  });
}
