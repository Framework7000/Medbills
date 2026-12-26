import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/state/providers.dart';

void main() {
  testWidgets('a new bill line glides in and the total is right at once; an edited line lights up', (tester) async {
    tester.view.physicalSize = const Size(1440, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
    await tester.pumpAndSettle();

    final searchField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Medicine, generic or barcode',
    );
    await tester.enterText(searchField, 'Dolo 650');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dolo 650 Tablet'));
    await tester.pumpAndSettle(); // quantity dialog opens with a default quantity

    // The line glides in; what is to be paid never shows anything but the
    // right amount, from the first moment.
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    String toPay() => formatRupees(container.read(cartProvider).toPayPaise);
    expect(container.read(cartProvider).lines, hasLength(1));
    expect(find.text(toPay()), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('Dolo 650 Tablet'), findsWidgets);

    // Changing an existing line's quantity lights it up rather than silently
    // updating — some animation must be mid-flight right after the tap.
    final before = toPay();
    await tester.tap(find.byTooltip('One pack more'));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    expect(toPay(), isNot(before));
    expect(find.text(toPay()), findsWidgets);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
