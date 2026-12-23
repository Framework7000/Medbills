import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/batch_correction.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/loose_return.dart';
import 'package:nuskha_pms/platform/device_notes.dart';
import 'package:nuskha_pms/presentation/billing/billing_screen.dart';
import 'package:nuskha_pms/presentation/sales/invoice_view.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/state/cart.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';
import '../support/lossy_repository.dart';

void main() {
  final dolo = medicine('dolo');
  final pan = medicine('pan', name: 'Pan 40', unitsPerPack: 10);
  final azee = medicine('azee', name: 'Azee 500', unitsPerPack: 5, schedule: ScheduleType.scheduleH1);
  late LossyRepository repo;
  late MemoryNotes notes;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 350));
    }
  }

  Future<ProviderContainer> open(WidgetTester tester, {Size size = const Size(1440, 900)}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        currentUserProvider.overrideWithValue(testUser),
        deviceNotesProvider.overrideWithValue(notes),
        clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
      ],
      child: MaterialApp(theme: buildTheme(), home: const BillingScreen()),
    ));
    await settle(tester);
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  Future<void> onWindows(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  CartState bill(ProviderContainer c) => c.read(cartProvider);

  Future<void> add(WidgetTester tester, ProviderContainer c, String id, int units) async {
    final stock = c.read(stockIndexProvider).value![id]!;
    c.read(cartProvider.notifier).addMedicine(stock.medicine, stock.batches, units);
    await settle(tester);
  }

  Future<int> unitsOf(WidgetTester tester, String id) async => (await tester.runAsync(() => repo.watchBatches().first))!
      .where((b) => b.medicineId == id)
      .fold<int>(0, (sum, b) => sum + b.quantity);

  Future<List<SaleInvoice>> sales(WidgetTester tester) async =>
      (await tester.runAsync(() => repo.watchRecentSales().first))!;

  Future<void> complete(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
    await settle(tester);
  }

  setUp(() async {
    notes = MemoryNotes();
    repo = LossyRepository();
    await repo.receiveStock(receipt(dolo, packs: 10)); // 150 tablets, ₹33.60 a strip
    await repo.receiveStock(receipt(pan, batchNumber: 'PAN1', packs: 10));
    await repo.receiveStock(receipt(azee, batchNumber: 'AZ1', packs: 10));
  });

  group('Hold', () {
    testWidgets('F4 puts the bill aside; its chip brings it back and the other one waits', (tester) => onWindows(() async {
          final c = await open(tester);
          expect(find.byKey(const ValueKey('hold-bill')), findsNothing, reason: 'nothing to hold yet');
          await add(tester, c, 'dolo', 15);
          await tester.sendKeyEvent(LogicalKeyboardKey.f4);
          await settle(tester);
          expect(bill(c).hasAnything, isFalse);
          expect(find.text('New bill'), findsOneWidget);

          await add(tester, c, 'pan', 10);
          await tester.tap(find.textContaining('Dolo 650  ₹', findRichText: true).hitTestable());
          await settle(tester);
          expect(bill(c).lines.single.medicineId, 'dolo');
          expect(c.read(heldBillsProvider).single.cart.lines.single.medicineId, 'pan');

          // Both are on this device, should it lose power now.
          expect(notes.notes.keys, unorderedEquals(['bill-$storeId-u', 'held-$storeId']));

          await tester.tap(find.byTooltip('Remove').hitTestable());
          await settle(tester);
          expect(find.text('Remove this bill?'), findsOneWidget);
          await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
          await settle(tester);
          expect(c.read(heldBillsProvider), isEmpty);
          expect(find.text('On hold'), findsNothing);
          expect(await unitsOf(tester, 'pan'), 100, reason: 'a held bill never touched the stock');
          expect(tester.takeException(), isNull);
        }));

    testWidgets('a bill brought back shows the price the stock has now', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 15);
          await tester.tap(find.byKey(const ValueKey('hold-bill')));
          await settle(tester);
          final b = (await tester.runAsync(() => repo.watchBatches().first))!.firstWhere((b) => b.medicineId == 'dolo');
          await tester.runAsync(() => repo.correctBatch(
              b.id,
              BatchCorrection(
                  expiryDate: b.expiryDate, receivedAt: b.createdAt, mrpPaise: 4500, purchasePricePaise: b.purchasePricePaise)));
          await settle(tester);
          await tester.tap(find.textContaining('Dolo 650  ₹', findRichText: true).hitTestable());
          await settle(tester);
          expect(bill(c).summary.payablePaise, 4500);
        }));
  });

  testWidgets('↓ and ↑ move the marked medicine, Enter takes it', (tester) => onWindows(() async {
        await open(tester);
        final search = find.byType(TextField).first;
        await tester.enterText(search, 'para'); // the generic of all three
        await settle(tester);
        ListTile row(String name) => tester.widget<ListTile>(find.ancestor(of: find.text(name), matching: find.byType(ListTile)));
        expect(row('Azee 500').selected, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(row('Pan 40').selected, isTrue, reason: 'it stays on the last one');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(row('Dolo 650').selected, isTrue);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester);
        expect(find.descendant(of: find.byType(Dialog), matching: find.textContaining('Dolo 650')), findsWidgets);
      }));

  group('The internet drops before the answer is back:', () {
    testWidgets('the bill is found on record by itself, and can be opened', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 15);
          repo.lostSales = 1;
          await complete(tester);
          expect(bill(c).hasAnything, isFalse, reason: 'nothing is left to complete');
          expect(find.text('Sale complete'), findsNothing);
          final sale = (await sales(tester)).single;
          expect(find.text('${sale.invoiceNumber} was already saved (₹34.00).'), findsOneWidget);
          expect(await unitsOf(tester, 'dolo'), 135);

          await tester.tap(find.text('Open bill'));
          await settle(tester);
          expect(find.byType(InvoiceScreen), findsOneWidget);
        }));

    testWidgets('completed again while still offline: the same bill, not a second one', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 15);
          repo
            ..lostSales = 1
            ..offline = Completer<void>();
          await complete(tester);
          expect(find.textContaining('Can\'t reach the server'), findsOneWidget);
          expect(bill(c).hasAnything, isTrue, reason: 'nobody knows yet: the bill stays');

          await complete(tester);
          expect(find.text('Sale complete'), findsOneWidget);
          expect(await sales(tester), hasLength(1));
          expect(await unitsOf(tester, 'dolo'), 135);
          repo.offline!.complete();
          await settle(tester);
          expect(bill(c).hasAnything, isFalse);
          expect(tester.takeException(), isNull);
        }));

    testWidgets('MedBills closed in between: the bill comes back, and is found', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 15);
          repo
            ..lostSales = 1
            ..offline = Completer<void>();
          await complete(tester);
          await tester.pumpWidget(const SizedBox());
          repo.offline!.complete();
          repo.offline = null;

          final after = await open(tester);
          expect(bill(after).hasAnything, isFalse);
          expect(find.textContaining('was already saved'), findsOneWidget);
          expect(await sales(tester), hasLength(1));
        }));

    testWidgets('a medicine added after that goes on a new bill, never lost', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 15);
          repo
            ..lostSales = 1
            ..offline = Completer<void>();
          await complete(tester);
          await add(tester, c, 'pan', 10);
          repo.offline!.complete();
          await settle(tester);
          expect(bill(c).lines.single.medicineId, 'pan');
          expect(find.textContaining('Added after that: 1 medicine on a new bill.'), findsOneWidget);
          expect(await unitsOf(tester, 'pan'), 100);

          repo.offline = null;
          await complete(tester);
          expect(await sales(tester), hasLength(2));
          expect(await unitsOf(tester, 'pan'), 90);
        }));

    testWidgets('a medicine handed back on the bill is taken back once', (tester) => onWindows(() async {
          final c = await open(tester);
          await add(tester, c, 'dolo', 30);
          final stock = c.read(stockIndexProvider).value!['pan']!;
          c.read(cartProvider.notifier).addReturn(LooseReturn.line(medicine: pan, batch: stock.batches.single, units: 10));
          await settle(tester);
          repo.lostReturns = 1;
          await complete(tester);
          final sale = (await sales(tester)).single;
          expect(find.textContaining('${sale.invoiceNumber} is saved, the medicine handed back is not yet.'), findsOneWidget);
          expect(bill(c).hasAnything, isTrue);

          await complete(tester);
          expect(find.text('Sale complete'), findsOneWidget);
          expect(await sales(tester), hasLength(1));
          expect(await unitsOf(tester, 'dolo'), 120);
          expect(await unitsOf(tester, 'pan'), 110);
          expect((await sales(tester)).single.refundedPaise, 3360);
        }));

    testWidgets('on a phone the message is on the checkout sheet, not behind it', (tester) async {
      final c = await open(tester, size: const Size(412, 915));
      await add(tester, c, 'dolo', 15);
      await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
      await settle(tester);
      repo
        ..lostSales = 1
        ..offline = Completer<void>();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Complete sale'));
      await complete(tester);
      final message = find.textContaining('Can\'t reach the server');
      expect(message.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Complete sale'), findsOneWidget, reason: 'still on the sheet');

      // The answer comes after all: the sheet closes, the bill is done.
      repo.offline!.complete();
      await settle(tester);
      expect(find.widgetWithText(FilledButton, 'Complete sale'), findsNothing);
      expect(bill(c).hasAnything, isFalse);
      expect(find.textContaining('was already saved').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a bill half made when MedBills closed is there again, and says since when', (tester) => onWindows(() async {
        final before = CartNotifier()
          ..addMedicine(dolo, (await tester.runAsync(() => repo.watchBatches().first))!.where((b) => b.medicineId == 'dolo').toList(), 15);
        notes.notes['bill-$storeId-u'] = jsonEncode({
          'at': DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch,
          'bill': before.bill.toMap(),
        });
        before.dispose();
        final c = await open(tester);
        expect(bill(c).lines.single.name, 'Dolo 650');
        final strip = find.byKey(const ValueKey('brought-back'));
        expect(tester.widget<Text>(strip).data, startsWith('Unfinished bill from yesterday, '));
        await tester.tap(find.byTooltip('One pack more'));
        await settle(tester);
        expect(strip, findsNothing);
        expect(bill(c).lines.single.quantity, 30);
      }));

  group('A customer the shop knows', () {
    Future<void> soldBefore(WidgetTester tester) => tester.runAsync(() => repo.checkout(CheckoutRequest(
          lines: [
            CheckoutLineRequest(medicineId: 'dolo', batchId: receipt(dolo).batchId, quantity: 30),
            CheckoutLineRequest(medicineId: 'pan', batchId: receipt(pan, batchNumber: 'PAN1').batchId, quantity: 5),
          ],
          paymentMode: PaymentMode.cash,
          customerName: 'Ramesh Patel',
          customerPhone: '9876543210',
        )));

    testWidgets('their number brings their name and last bill; the same medicines are one tap', (tester) => onWindows(() async {
          await soldBefore(tester);
          final c = await open(tester);
          await tester.enterText(find.widgetWithText(TextField, 'Mobile (WhatsApp bill)'), '98765 43210');
          await settle(tester);
          expect(bill(c).customerName, 'Ramesh Patel');
          expect(find.byKey(const ValueKey('known-customer')), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('same-again')));
          await settle(tester);
          expect(bill(c).unitsByBatch.values, [30, 5]);
          expect(bill(c).customerName, 'Ramesh Patel');

          // Rubbed out to type another name: it doesn't come back.
          await tester.enterText(find.widgetWithText(TextField, 'Name (optional)'), '');
          await settle(tester);
          expect(bill(c).customerName, '');
          await tester.enterText(find.widgetWithText(TextField, 'Name (optional)'), 'S');
          await settle(tester);
          expect(bill(c).customerName, 'S');
        }));

    testWidgets('a typed name is never replaced; an unknown number brings nothing', (tester) => onWindows(() async {
          await soldBefore(tester);
          final c = await open(tester);
          await tester.enterText(find.widgetWithText(TextField, 'Name (optional)'), 'Suresh');
          await tester.enterText(find.widgetWithText(TextField, 'Mobile (WhatsApp bill)'), '9876543210');
          await settle(tester);
          expect(bill(c).customerName, 'Suresh');
          await tester.enterText(find.widgetWithText(TextField, 'Mobile (WhatsApp bill)'), '9000000000');
          await settle(tester);
          expect(find.byKey(const ValueKey('known-customer')).hitTestable(), findsNothing);
        }));

    testWidgets('Bill again: the old bill\'s medicines on a new one, the one being made on hold', (tester) => onWindows(() async {
          await soldBefore(tester);
          final c = await open(tester);
          await add(tester, c, 'pan', 10);
          final old = (await sales(tester)).single;
          unawaited(showInvoice(tester.element(find.byType(BillingScreen)), old));
          await settle(tester);
          await tester.tap(find.byKey(const ValueKey('bill-again')));
          await settle(tester);
          expect(find.byType(InvoiceScreen), findsNothing);
          expect(bill(c).unitsByBatch.values, [30, 5]);
          expect((bill(c).customerName, bill(c).customerPhone), ('Ramesh Patel', '9876543210'));
          expect(c.read(heldBillsProvider).single.cart.unitsByBatch.values, [10]);
          expect(find.textContaining('The bill you were making is on hold.'), findsOneWidget);
        }));
  });

  group('What to pay and its button', () {
    testWidgets('the button says what it will do', (tester) => onWindows(() async {
          final c = await open(tester);
          bool ready(String label) =>
              tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed != null;
          expect(ready('Complete sale'), isFalse, reason: 'an empty bill');
          final stock = c.read(stockIndexProvider).value!['pan']!;
          c
              .read(cartProvider.notifier)
              .addReturn(LooseReturn.line(medicine: stock.medicine, batch: stock.batches.first, units: 10));
          await settle(tester);
          expect(ready('Complete return'), isTrue, reason: 'only medicines handed back');
          await add(tester, c, 'dolo', 15);
          expect(ready('Complete sale'), isTrue, reason: 'sold and handed back');
        }));

    testWidgets('stay in one place on a small laptop screen, however long the list above', (tester) => onWindows(() async {
          final c = await open(tester, size: const Size(1093, 560));
          await add(tester, c, 'azee', 5); // Schedule H1: one line more above the button
          c.read(cartProvider.notifier).setPaymentMode(PaymentMode.split);
          await settle(tester);
          final button = find.widgetWithText(FilledButton, 'Complete sale').hitTestable();
          expect(button, findsOneWidget);
          final at = tester.getRect(button);
          expect(at.bottom, lessThanOrEqualTo(560));
          await tester.drag(find.byKey(const ValueKey('split-cash')), const Offset(0, -200));
          await settle(tester);
          expect(tester.getRect(button), at);
          expect(find.byKey(const ValueKey('to-pay')).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }));

    testWidgets('no message lies over them, on a computer or on a phone', (tester) async {
      Future<void> message(Finder button) async {
        final said = tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
        expect(said.overlaps(tester.getRect(button)), isFalse, reason: 'message at $said');
        expect(button.hitTestable(), findsOneWidget);
        expect(find.byType(SnackBar), findsOneWidget);
        await settle(tester); // fully in: only now does its time start
        await tester.pump(const Duration(seconds: 7));
        await settle(tester);
        expect(find.byType(SnackBar), findsNothing);
      }

      for (final size in const [Size(1366, 768), Size(1093, 614), Size(900, 600), Size(412, 915), Size(360, 640)]) {
        final c = await open(tester, size: size);
        c.read(cartProvider.notifier).clear();
        await add(tester, c, 'dolo', 15);
        c.read(cartProvider.notifier).setPaymentMode(PaymentMode.split); // and no cash typed: it says so
        await settle(tester);
        if (size.width < 900) {
          // Over the medicines, not over the way to check out.
          await tester.enterText(find.byType(TextField).first, 'zzz');
          await settle(tester);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump(const Duration(milliseconds: 600));
          await message(find.widgetWithText(FilledButton, 'Checkout'));
          await tester.enterText(find.byType(TextField).first, '');
          await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
          await settle(tester);
        }
        await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
        await tester.pump(const Duration(milliseconds: 600));
        await message(find.widgetWithText(FilledButton, 'Complete sale'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on a phone with its keyboard open the number can still be typed, and the button reached', (tester) async {
      final c = await open(tester, size: const Size(360, 640));
      await add(tester, c, 'dolo', 15);
      await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
      await settle(tester);
      final button = find.widgetWithText(FilledButton, 'Complete sale');
      expect(tester.getRect(button.hitTestable()).bottom, inInclusiveRange(600, 640), reason: 'at the thumb');

      final mobile = find.widgetWithText(TextField, 'Mobile (WhatsApp bill)');
      await tester.showKeyboard(mobile);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await settle(tester);
      tester.testTextInput.enterText('98765');
      await settle(tester);
      expect(bill(c).customerPhone, '98765', reason: 'the field keeps the keyboard while the sheet changes');
      tester.testTextInput.enterText('9876543210');
      await settle(tester);
      expect(bill(c).customerPhone, '9876543210');
      expect(mobile.hitTestable(), findsOneWidget);
      expect(tester.getRect(mobile).bottom, lessThanOrEqualTo(340), reason: 'above the keyboard');

      await tester.drag(mobile, const Offset(0, -700));
      await settle(tester);
      expect(button.hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('to-pay')), findsOneWidget);

      tester.view.viewInsets = FakeViewPadding.zero;
      await settle(tester);
      expect(tester.getRect(button.hitTestable()).bottom, inInclusiveRange(600, 640));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a doctor who wrote before is offered with the registration number', (tester) => onWindows(() async {
        await tester.runAsync(() => repo.checkout(CheckoutRequest(
              lines: [CheckoutLineRequest(medicineId: 'azee', batchId: receipt(azee, batchNumber: 'AZ1').batchId, quantity: 5)],
              paymentMode: PaymentMode.cash,
              prescription: const PrescriptionRecord(
                  patientName: 'P', patientPhone: '9876543210', doctorName: 'Dr. A.K. Sharma', doctorRegistrationNumber: 'MP-101'),
            )));
        final c = await open(tester);
        await add(tester, c, 'azee', 5);
        await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
        await settle(tester);
        final doctor = find.widgetWithText(TextFormField, 'Doctor name');
        final number = find.widgetWithText(TextFormField, 'Doctor registration no.');
        String text(Finder f) => tester.widget<TextFormField>(f).controller!.text;
        await tester.enterText(doctor, 'shar');
        await settle(tester);
        await tester.tap(find.text('MP-101'));
        await settle(tester);
        expect((text(doctor), text(number)), ('Dr. A.K. Sharma', 'MP-101'));

        // Someone else's name: the number of the one picked goes with it.
        await tester.enterText(doctor, 'Dr Neha');
        await settle(tester);
        expect(text(number), '');
        await tester.tap(find.text('Back to bill'));
        await settle(tester);
        expect(bill(c).hasAnything, isTrue);
        expect(await sales(tester), hasLength(1));
      }));

  testWidgets('after a cash sale: the change for a bigger note, and Esc for the next customer', (tester) => onWindows(() async {
        final c = await open(tester);
        await add(tester, c, 'dolo', 15);
        await complete(tester);
        final change = find.descendant(of: find.byKey(const ValueKey('cash-change')), matching: find.byType(Text));
        expect(tester.widget<Text>(change).data!.replaceAll('\u00A0', ' ').replaceAll('\n', ' · '),
            '₹50: ₹16 back · ₹100: ₹66 back · ₹500: ₹466 back');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);
        expect(find.byType(InvoiceScreen), findsNothing);

        // Paid by UPI: there is no change to give.
        await add(tester, c, 'pan', 10);
        await tester.tap(find.byKey(const ValueKey('pay-upi')));
        await settle(tester);
        await complete(tester);
        expect(find.byKey(const ValueKey('cash-change')), findsNothing);
      }));
}
