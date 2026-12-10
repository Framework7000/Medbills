import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart' show PaymentMode;
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/supplier_ledger.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/home_shell.dart' show paymentsLabel;
import 'package:nuskha_pms/presentation/inventory/inventory_screen.dart' show MedicineDetailScreen;
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What Yash bhaiya asked for, done the way he would do it, on the counter
/// computer and on the phone: sell cheaper with a discount, take a return,
/// fix a stock count, enter an old supplier bill and pay it, see the P&L.
Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  await load('WorkSans', ['assets/fonts/WorkSans-Regular.ttf', 'assets/fonts/WorkSans-Bold.ttf']);
  await load('Poppins', [
    'assets/fonts/Poppins-Regular.ttf',
    'assets/fonts/Poppins-Medium.ttf',
    'assets/fonts/Poppins-SemiBold.ttf',
    'assets/fonts/Poppins-Bold.ttf',
  ]);
  final outfit = Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Outfit')).toList();
  if (outfit.isNotEmpty) await load('Outfit', outfit);
  await load('NotoSansDevanagari', ['assets/fonts/NotoSansDevanagari-Regular.ttf']);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String label) async {
  // A phone page opened from "More" sits over the bar: go back to it first.
  while (find.byType(NavigationBar).hitTestable().evaluate().isEmpty &&
      find.byType(NavigationRail).hitTestable().evaluate().isEmpty) {
    await tester.pageBack();
    await tester.pumpAndSettle();
  }
  final rail = find.byType(NavigationRail);
  if (rail.evaluate().isNotEmpty) {
    await tester.tap(find.descendant(of: rail, matching: find.text(label == paymentsLabel ? 'Payments' : label)));
  } else {
    final bar = find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
    if (bar.evaluate().isNotEmpty) {
      await tester.tap(bar);
    } else {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('More')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, label));
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  for (final size in const [Size(1440, 900), Size(412, 915)]) {
    final w = size.width.toInt();

    Future<ProviderContainer> start(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ProviderScope(child: MedBillsApp()));
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    }

    testWidgets('sell below MRP with a bill discount, then take a return ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      final stock = container.read(stockIndexProvider).value!;
      final item = stock.values.firstWhere((s) => s.sellableUnits >= s.medicine.unitsPerPack * 2 && s.medicine.scheduleType.isSellable && !s.medicine.scheduleType.requiresRegisterEntry);
      final perPack = item.medicine.unitsPerPack;
      container.read(cartProvider.notifier).addMedicine(item.medicine, item.batches, perPack * 2);
      await tester.pumpAndSettle();
      final mrp = container.read(cartProvider).lines.single.mrpPaise;

      // −10% on the line.
      await tester.tap(find.byKey(const ValueKey('price-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('−10%'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();
      final rate = container.read(cartProvider).lines.single.ratePaise!;
      expect(rate, (mrp * 90 * 2 + 100) ~/ 200);
      expect(tester.takeException(), isNull);

      // Phone: the totals live in the checkout sheet.
      if (find.byKey(const ValueKey('bill-discount-row')).evaluate().isEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('bill-discount-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('bill-discount')), '2');
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(container.read(cartProvider).appliedBillDiscountPaise, 200);
      expect(find.text('Discount'), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'checkout panel with discount rows');

      await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
      await _settle(tester);
      expect(find.text('Sale complete'), findsOneWidget);
      final sale = (await tester.runAsync(() => repo.watchRecentSales().first))!.first;
      expect(sale.discountPaise, sale.mrpTotalPaise - sale.grossPaise);
      expect(sale.grossPaise, sale.lines.single.lineTotalPaise);
      expect(sale.lines.single.lineTotalPaise, rate * 2 - 200);
      expect(find.text('Discount'), findsWidgets, reason: 'the bill shows it');
      expect(tester.takeException(), isNull, reason: 'invoice with discount');

      // The customer brings one pack back.
      await tester.tap(find.byKey(const ValueKey('return-items')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('return-more-0')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'return dialog');
      await tester.tap(find.widgetWithText(FilledButton, 'Return'));
      await _settle(tester);
      final after = (await tester.runAsync(() => repo.watchRecentSales().first))!.first;
      expect(after.returnedUnits, [perPack]);
      expect(after.refundedPaise, (after.lines.single.lineTotalPaise / 2).round());
      expect(find.text('Net after returns'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a customer returns medicine from the Returns page; the medicine shows its whole story ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      final stock = container.read(stockIndexProvider).value!;
      final item = stock.values.firstWhere((s) =>
          s.sellableBatches.any((b) => b.quantity >= s.medicine.unitsPerPack * 3) &&
          s.medicine.scheduleType.isSellable &&
          !s.medicine.scheduleType.requiresRegisterEntry);
      final perPack = item.medicine.unitsPerPack;
      final batch = item.sellableBatches.firstWhere((b) => b.quantity >= perPack * 3);
      container.read(cartProvider.notifier).addMedicine(item.medicine, [batch], perPack * 2);
      await tester.pumpAndSettle();
      if (find.widgetWithText(FilledButton, 'Complete sale').hitTestable().evaluate().isEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
      await _settle(tester);
      final sale = (await tester.runAsync(() => repo.watchRecentSales().first))!.first;
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      // Returns, in the menu: find the bill by its number and take one pack back.
      await _open(tester, 'Returns');
      await tester.enterText(find.byKey(const ValueKey('returns-search')), sale.invoiceNumber.toLowerCase());
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(sale.invoiceNumber).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('return-more-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Return'));
      await _settle(tester);
      final after = (await tester.runAsync(() => repo.watchRecentSales().first))!.firstWhere((s) => s.id == sale.id);
      expect(after.returnedUnits, [perPack]);
      expect(find.byKey(const ValueKey('recent-returns')), findsOneWidget, reason: 'listed under recent returns');
      expect(tester.takeException(), isNull);

      // Stock → the medicine: sold on 1 bill, 1 pack returned, where it came from.
      await _open(tester, 'Stock');
      await tester.enterText(find.byType(TextField).first, item.medicine.name);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.medicine.name).last);
      await _settle(tester);
      final page = find.descendant(of: find.byType(MedicineDetailScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('ledger-sold')), 400, scrollable: page);
      expect(find.descendant(of: find.byKey(const ValueKey('ledger-sold')), matching: find.textContaining('1 bill')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('ledger-returned')), matching: find.text('0')), findsNothing,
          reason: 'one pack came back');
      expect(find.byKey(const ValueKey('ledger-amount')), findsOneWidget, reason: 'the owner sees the business amount');

      // Month by month: this month's row is there; tapping it narrows everything to the month.
      final now = DateTime.now();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('ledger-months')), 400, scrollable: page);
      final row = find.byKey(ValueKey('month-row-${now.year}-${now.month}'));
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('ledger-period')), -400, scrollable: page);
      expect(tester.widget<Text>(find.byKey(const ValueKey('ledger-period'))).data, contains('${now.year}'),
          reason: 'the story now shows one month, not "All time"');
      await tester.scrollUntilVisible(find.text('Where it came from'), 400, scrollable: page);
      expect(find.text('Where it came from'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('medicine handed back: without a bill on Returns, and on a new bill in Billing ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      final stock = container.read(stockIndexProvider).value!;
      final item = stock.values.firstWhere((s) =>
          s.sellableBatches.any((b) => b.quantity >= s.medicine.unitsPerPack * 3) &&
          s.medicine.unitsPerPack > 1 &&
          s.medicine.scheduleType.isSellable &&
          !s.medicine.scheduleType.requiresRegisterEntry);
      final name = item.medicine.name;
      Future<int> unitsLeft() async =>
          (await tester.runAsync(() => repo.watchBatches().first))!
              .where((b) => b.medicineId == item.medicine.id)
              .fold<int>(0, (sum, b) => sum + b.quantity);
      Future<void> chooseInDialog() async {
        await tester.enterText(find.byKey(const ValueKey('return-medicine-search')), name.substring(0, 5));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(name)).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('return-done')));
        await _settle(tester);
      }

      // Returns → Return medicine: no bill needed; one pack back to stock.
      final before = await unitsLeft();
      await _open(tester, 'Returns');
      await tester.tap(find.byKey(const ValueKey('return-medicine')));
      await tester.pumpAndSettle();
      await chooseInDialog();
      expect(await unitsLeft(), before + item.medicine.unitsPerPack);
      expect(find.text('Without bill · Walk-in Customer'), findsOneWidget, reason: 'listed under recent returns');
      expect(tester.takeException(), isNull);

      // Billing: buy 2 packs and hand 1 back on the same bill.
      await _open(tester, 'Billing');
      container.read(cartProvider.notifier).addMedicine(item.medicine, item.batches, item.medicine.unitsPerPack * 2);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bill-return')));
      await tester.pumpAndSettle();
      await chooseInDialog();
      final cart = container.read(cartProvider);
      expect(cart.returns, hasLength(1));
      expect(find.byKey(const ValueKey('cart-return-0')), findsOneWidget);
      expect(cart.toPayPaise, cart.summary.payablePaise - cart.returnPaise);
      if (find.widgetWithText(FilledButton, 'Complete sale').hitTestable().evaluate().isEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Returned medicines'), findsOneWidget);
      expect(find.text('To pay'), findsOneWidget);
      final afterReturn = await unitsLeft();
      await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
      await _settle(tester);
      final sale = (await tester.runAsync(() => repo.watchRecentSales().first))!.first;
      expect(sale.refundedPaise, cart.returnPaise);
      expect(await unitsLeft(), afterReturn - item.medicine.unitsPerPack * 2 + item.medicine.unitsPerPack);
      expect(find.text('Collect ${formatRupees(sale.payablePaise - sale.refundedPaise)}'), findsOneWidget,
          reason: 'only the difference is collected');
      expect(container.read(cartProvider).hasAnything, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reports: older months in one tap, and every medicine sold with search and sort ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      final stock = container.read(stockIndexProvider).value!.values
          .where((s) =>
              s.sellableBatches.any((b) => b.quantity >= s.medicine.unitsPerPack * 2) &&
              s.medicine.scheduleType.isSellable &&
              !s.medicine.scheduleType.requiresRegisterEntry)
          .take(12)
          .toList();
      expect(stock, hasLength(12));
      // Twelve different medicines sold today; the first one sold twice as much.
      await tester.runAsync(() async {
        for (final (i, s) in stock.indexed) {
          final b = s.sellableBatches.firstWhere((b) => b.quantity >= s.medicine.unitsPerPack * 2);
          await repo.checkout(CheckoutRequest(
            lines: [CheckoutLineRequest(medicineId: s.medicine.id, batchId: b.id, quantity: s.medicine.unitsPerPack * (i == 0 ? 2 : 1))],
            paymentMode: PaymentMode.cash,
          ));
        }
      });
      await _settle(tester);
      await _open(tester, 'Reports');

      // The card shows ten; See all opens every medicine sold.
      final seeAll = find.byKey(const ValueKey('see-all-medicines'));
      await tester.scrollUntilVisible(seeAll, 400, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(seeAll);
      await tester.pumpAndSettle();
      expect(find.text('See all 12 medicines'), findsOneWidget);
      await tester.tap(seeAll);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sold-total')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('sold-total'))).data, startsWith('12 medicines'));
      for (final s in stock) {
        expect(find.byKey(ValueKey('sold-${s.medicine.id}')).hitTestable().evaluate().isNotEmpty ||
            find.byKey(ValueKey('sold-${s.medicine.id}'), skipOffstage: false).evaluate().isNotEmpty, isTrue,
            reason: '${s.medicine.name} is in the full list');
      }
      // Search narrows it; clearing brings everything back.
      final first = stock.first.medicine;
      await tester.enterText(find.byKey(const ValueKey('sold-search')), first.name.substring(0, 4).toLowerCase());
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('sold-${first.id}')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('sold-search')), 'zzzzqq');
      await tester.pumpAndSettle();
      expect(find.textContaining('No medicine matches'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('sold-search')), '');
      await tester.pumpAndSettle();
      // Sorting by amount puts the dearest first; A to Z is alphabetical.
      await tester.tap(find.byKey(const ValueKey('sort-name')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Tap a medicine: its own page.
      await tester.ensureVisible(find.byKey(ValueKey('sold-${first.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('sold-${first.id}')));
      await tester.pumpAndSettle();
      expect(find.text(first.name), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // An older month is one tap: three months back, named as a whole month.
      final now = DateTime.now();
      final older = DateTime(now.year, now.month - 3);
      final chip = find.byKey(ValueKey('month-${older.year}-${older.month}'));
      await tester.scrollUntilVisible(chip, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text(DateFormat('MMMM yyyy').format(older)), findsWidgets, reason: 'the report is for that month');
      expect(find.text('No sales.'), findsWidgets, reason: 'nothing was sold that long ago in the demo');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a bill is edited later (more strips, Cash + UPI), same number, stock moved ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      final stock = container.read(stockIndexProvider).value!;
      final item = stock.values.firstWhere((s) =>
          s.sellableBatches.any((b) => b.quantity >= s.medicine.unitsPerPack * 4) &&
          s.medicine.scheduleType.isSellable &&
          !s.medicine.scheduleType.requiresRegisterEntry);
      final perPack = item.medicine.unitsPerPack;
      final batch = item.sellableBatches.firstWhere((b) => b.quantity >= perPack * 4);
      container.read(cartProvider.notifier).addMedicine(item.medicine, [batch], perPack);
      await tester.pumpAndSettle();
      if (find.widgetWithText(FilledButton, 'Complete sale').hitTestable().evaluate().isEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
      await _settle(tester);
      final sale = (await tester.runAsync(() => repo.watchRecentSales().first))!.first;
      Future<int> left() async =>
          (await tester.runAsync(() => repo.watchBatches().first))!.firstWhere((b) => b.id == batch.id).quantity;
      final before = await left();

      // Edit: the bill opens on its own cart, with its line.
      await tester.tap(find.byKey(const ValueKey('edit-bill')));
      await _settle(tester);
      expect(find.text('Edit bill ${sale.invoiceNumber}'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'bill editor');
      // One more strip, twice: the bill's own strip counts as available.
      final more = perPack > 1 ? 'One pack more' : 'One more';
      await tester.tap(find.byTooltip(more).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(more).first);
      await tester.pumpAndSettle();
      if (find.byKey(const ValueKey('pay-split')).hitTestable().evaluate().isEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Checkout'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('pay-split')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('split-cash')), '10');
      await tester.pumpAndSettle();
      expect(find.textContaining('UPI: ₹'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Cash + UPI fields');
      await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
      await _settle(tester);

      final sales = (await tester.runAsync(() => repo.watchRecentSales().first))!;
      final edited = sales.firstWhere((s) => s.revisionOf == sale.id);
      expect(edited.invoiceNumber, sale.invoiceNumber);
      expect(edited.lines.single.quantity, perPack * 3);
      expect((edited.paymentMode.name, edited.cashPaise, edited.upiPaise), ('split', 1000, edited.payablePaise - 1000));
      expect(await left(), before - perPack * 2);
      expect(sales.firstWhere((s) => s.id == sale.id).isReplaced, isTrue);
      expect(find.byKey(const ValueKey('edited-note')), findsOneWidget, reason: 'the corrected bill is shown');
      expect(find.textContaining('Cash ₹10.00 + UPI'), findsWidgets);
      expect(container.read(cartProvider).isEmpty, isTrue, reason: 'the counter cart was never touched');
      expect(tester.takeException(), isNull);
    });

    testWidgets('scanned supplier bills can be searched by supplier, bill number or medicine ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      await tester.runAsync(() async {
        await repo.createBillScan(
            draft: const BillDraft(supplierName: 'Vandana Medical', invoiceNumber: 'GC33408', lines: [
              BillDraftLine(rawText: '', medicineName: 'Entromax Respules', batchNumber: 'AE1'),
            ]),
            ocrText: '');
        await repo.createBillScan(draft: const BillDraft(supplierName: 'R. P Associates', invoiceNumber: 'CM014726'), ocrText: '');
      });
      await _settle(tester);
      await _open(tester, 'Purchases');
      await tester.tap(find.text(size.width > 900 ? 'Scanned bills' : 'Bills').last);
      await tester.pumpAndSettle();
      expect(find.text('Vandana Medical'), findsOneWidget);
      expect(find.text('R. P Associates'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('bill-scan-search')), 'cm0147');
      await tester.pumpAndSettle();
      expect(find.text('R. P Associates'), findsOneWidget);
      expect(find.text('Vandana Medical'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('bill-scan-search')), 'entromax');
      await tester.pumpAndSettle();
      expect(find.text('Vandana Medical'), findsOneWidget);
      expect(find.text('R. P Associates'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('bill-scan-search')), 'nothing like this');
      await tester.pumpAndSettle();
      expect(find.textContaining('No bill matches'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the order list shows what is out or low, grouped by distributor, ready to send ($w wide)', (tester) async {
      await start(tester);
      await _open(tester, 'Stock');
      await tester.tap(find.byKey(const ValueKey('order-list')));
      await tester.pumpAndSettle();
      expect(find.text('Order list'), findsWidgets);
      expect(find.textContaining('medicines out or low'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Send'), findsWidgets);
      // One pack more on the first line.
      final before = find.byTooltip('One pack more').first;
      await tester.tap(before);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a colour theme and a bigger text size are chosen in Settings and kept ($w wide)', (tester) async {
      await start(tester);
      await _open(tester, 'Settings');
      Finder settingsList() => find.ancestor(of: find.text('Store'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('palette-ocean')), 300, scrollable: settingsList());
      await tester.ensureVisible(find.byKey(const ValueKey('palette-ocean')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('palette-ocean')));
      await _settle(tester);
      expect(AppColors.primary, AppPalette.ocean.primary);
      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(prefs!.getString('appearance.palette'), 'ocean');
      expect(tester.takeException(), isNull);

      // The app comes back in the new colours, on the same section.
      if (size.width > 900) {
        final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
        expect(rail.selectedIndex, rail.destinations.length - 1, reason: 'still on Settings');
      }
      await _open(tester, 'Settings');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('text-size')), 300, scrollable: settingsList());
      await tester.ensureVisible(find.byKey(const ValueKey('text-size')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large'));
      await _settle(tester);
      expect(MediaQuery.of(tester.element(find.byKey(const ValueKey('text-size')))).textScaler.scale(10), closeTo(11.2, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('change a batch\'s stock count right on the stock screen ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      await _open(tester, 'Stock');
      expect(find.byKey(const ValueKey('stock-value')), findsOneWidget);
      expect(find.text('Stock value (cost)'), findsOneWidget);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      final chip = find.byWidgetPredicate((w) => w is ActionChip && w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('stock-'));
      await tester.tap(chip.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'stock dialog');
      await tester.enterText(find.byKey(const ValueKey('adjust-packs')), '23');
      if (find.byKey(const ValueKey('adjust-loose')).evaluate().isNotEmpty) {
        await tester.enterText(find.byKey(const ValueKey('adjust-loose')), '0');
      }
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _settle(tester);
      final id = '${((chip.evaluate().isEmpty ? null : chip.evaluate().first.widget.key) as ValueKey?)?.value ?? ''}';
      final batches = (await tester.runAsync(() => repo.watchBatches().first))!;
      final medicines = (await tester.runAsync(() => repo.watchMedicines().first))!;
      final b = batches.firstWhere((x) => 'stock-${x.id}' == id);
      final perPack = medicines.firstWhere((m) => m.id == b.medicineId).unitsPerPack;
      expect(b.quantity, 23 * perPack);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an old udhaar bill is entered, reminded and paid; P&L shows it ($w wide)', (tester) async {
      final container = await start(tester);
      final repo = container.read(repositoryProvider)!;
      await _open(tester, paymentsLabel);
      expect(find.text('Udhaar owed'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'empty Purchase & Payment');

      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Old bill (udhaar)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Distributor / MR'), 'Mahaveer Agencies');
      await tester.enterText(find.widgetWithText(TextField, 'Bill no.'), 'MA-77');
      await tester.enterText(find.byKey(const ValueKey('bill-amount')), '12500');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'bill dialog');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _settle(tester);

      SupplierLedger ledger() => container.read(supplierLedgerProvider).value!;
      expect(ledger().totalOutstandingPaise, 1250000);
      // Entered today with no due date: due in 30 days, not yet a reminder.
      expect(find.byKey(const ValueKey('payment-reminders')), findsNothing);

      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(PopupMenuItem<String>), matching: find.text('Payment')));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Paid to'), 'Mahaveer Agencies');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('payment-amount')), '5000');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('UPI')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'payment dialog');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _settle(tester);
      expect(ledger().totalOutstandingPaise, 750000);
      final pays = (await tester.runAsync(() => repo.watchSupplierPayments().first))!;
      expect(pays.single.amountPaise, 500000);
      expect(tester.takeException(), isNull);

      await _open(tester, 'Reports');
      expect(find.text('Plus / minus'), findsWidgets);
      expect(find.text('2 · Purchase & Payment'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'the P&L statement');
    });
  }
}
