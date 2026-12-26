import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/scenery/places.dart';
import 'package:nuskha_pms/presentation/widgets/warm_up.dart';

void main() {
  testWidgets('what comes later is drawn once behind the scenes, and nothing of it is left', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('Shop')));
    final before = tester.allWidgets.length;
    await tester.runAsync(() => WarmUp.draw(tester.view, const Everyday()));
    expect(tester.takeException(), isNull);
    for (final place in Place.values) {
      for (final bit in WarmUp.bitsOf(place, 1.25)) {
        bit();
      }
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.allWidgets, hasLength(before));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only where it is needed', (tester) async {
    expect(WarmUp.needed, isFalse, reason: 'not on a phone');
  });
}
