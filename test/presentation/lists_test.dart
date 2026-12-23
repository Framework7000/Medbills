import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/scan_link.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/platform/device_notes.dart';
import 'package:nuskha_pms/presentation/sales/bill_history_screen.dart';
import 'package:nuskha_pms/presentation/scan/sent_today.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';
import '../support/lossy_repository.dart';

/// Bills made [ago] days before today, however late the test runs.
class _Dated extends LossyRepository {
  final Map<String, int> ago = {};
  DateTime _day(int back) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - back, 11, 30);
  }

  @override
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300}) => super.watchRecentSales(limit: limit).map((all) => [
        for (final s in all) SaleInvoice.fromMap({...s.toMap(), 'createdAt': _day(ago[s.id] ?? 0)}),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
}

void main() {
  late _Dated repo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 350));
    }
  }

  Future<void> open(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        currentUserProvider.overrideWithValue(testUser),
        deviceNotesProvider.overrideWithValue(MemoryNotes()),
        clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
      ],
      child: MaterialApp(theme: buildTheme(), home: home),
    ));
    await settle(tester);
  }

  setUp(() async {
    repo = _Dated();
    await repo.receiveStock(receipt(medicine('dolo')));
  });

  testWidgets('Bills: each day has its own heading with how many and how much; a cancelled bill is no money',
      (tester) async {
    Future<SaleInvoice> bill(String customer, int packs, int ago) async {
      final sale = (await tester.runAsync(() => repo.checkout(CheckoutRequest(
            lines: [
              CheckoutLineRequest(medicineId: 'dolo', batchId: receipt(medicine('dolo')).batchId, quantity: packs * 15)
            ],
            paymentMode: PaymentMode.cash,
            customerName: customer,
          ))))!;
      repo.ago[sale.id] = ago;
      return sale;
    }

    await bill('Asha', 1, 0);
    await bill('Bala', 2, 1);
    final wrong = await bill('Chetan', 1, 1);
    await tester.runAsync(() => repo.cancelSale(wrong.id, 'Wrong medicine'));
    await bill('Divya', 1, 40);

    await open(tester, const BillHistoryScreen());
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('1 bill · ₹34.00'), findsNWidgets(2));
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('2 bills · ₹67.00'), findsOneWidget);

    // A search shows its own total, and the x puts everything back.
    await tester.enterText(find.byType(TextField), 'bala');
    await settle(tester);
    expect(find.text('Total ₹67.00'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
    await tester.tap(find.byTooltip('Clear'));
    await settle(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.byTooltip('Clear'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bills: another filter starts at its top', (tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        final sale = await repo.checkout(CheckoutRequest(
          lines: [CheckoutLineRequest(medicineId: 'dolo', batchId: receipt(medicine('dolo')).batchId, quantity: 1)],
          paymentMode: PaymentMode.cash,
          customerName: 'Customer $i',
        ));
        if (i < 20) await repo.cancelSale(sale.id, 'Wrong medicine');
      }
    });
    await open(tester, const BillHistoryScreen());
    double scrolled() => tester.state<ScrollableState>(find.byType(Scrollable).last).position.pixels;
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await settle(tester);
    expect(scrolled(), greaterThan(500));
    await tester.tap(find.text('Cancelled').first);
    await settle(tester);
    expect(scrolled(), 0);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('Sent today: a scan waits, then is on the bill; a supplier bill is to be checked', (tester) async {
    final scan = ScanEvent(
      id: 'scan1',
      storeId: storeId,
      stationId: 'c1',
      rawBarcode: 'dolo',
      medicineId: 'dolo',
      deviceLabel: 'Phone',
      createdBy: 'u',
      createdByName: 'Yash',
      scannedAt: DateTime.now(),
    );
    await tester.runAsync(() => repo.sendScan(scan));
    await tester.runAsync(
        () => repo.createBillScan(draft: const BillDraft(supplierName: 'Shree Sai Pharma', invoiceNumber: 'S1'), ocrText: ''));
    await open(tester, const Scaffold(body: SingleChildScrollView(child: SentToday())));
    expect(find.text('Sent today'), findsOneWidget);
    expect(find.text('Dolo 650'), findsOneWidget);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('Shree Sai Pharma'), findsOneWidget);
    expect(find.text('To be checked'), findsOneWidget);

    await tester.runAsync(() => repo.markScanDone('scan1'));
    await settle(tester);
    expect(find.text('Waiting'), findsNothing);
    expect(find.text('On the bill'), findsOneWidget);
  });

  testWidgets('a message with a button on it goes away by itself too', (tester) async {
    var opened = 0;
    await open(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMessage(context, 'Already saved.', action: 'Open bill', onAction: () => opened++),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open bill'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Already saved.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Already saved.'), findsNothing);
  });

  group('Facts on a line', () {
    List<String> broken(List<double> widths, double room) => [
          for (final (from, to) in FactsText.breakFacts(widths, 10, room)) '$from-$to',
        ];

    test('one line when they fit, else as few as possible and about equally long', () {
      expect(broken([50, 50, 50, 50], 230), ['0-4']);
      expect(broken([50, 50, 50, 50], 229), ['0-2', '2-4'], reason: 'not three and a lonely one');
      expect(broken([50, 50, 50], 120), ['0-1', '1-3'], reason: 'the first of two equally good ways');
      expect(broken([300, 20, 20], 100), ['0-1', '1-3'], reason: 'too long for any line: it has its own');
      expect(broken([], 100), isEmpty);
    });

    testWidgets('no line ends in the dot, and no fact is cut in two', (tester) async {
      Future<List<String>> lines(double width) async {
        await tester.pumpWidget(MaterialApp(
          theme: buildTheme(),
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: const FactsText(['Batch DM26J13', null, 'Exp 10/28', '', 'HSN 300490', 'GST 5%'])),
            ),
          ),
        ));
        final text = tester.widget<Text>(find.descendant(of: find.byType(FactsText), matching: find.byType(Text))).data!;
        final paragraph = tester.renderObject<RenderParagraph>(find.byType(RichText));
        final count = text.split('\n').length;
        expect(paragraph.size.height, moreOrLessEquals(count * paragraph.getFullHeightForCaret(const TextPosition(offset: 0)), epsilon: 2),
            reason: 'the lines it was broken into are the lines shown');
        return text.replaceAll('\u00A0', ' ').split('\n');
      }

      expect(await lines(700), ['Batch DM26J13 · Exp 10/28 · HSN 300490 · GST 5%']);
      expect(await lines(420), ['Batch DM26J13 · Exp 10/28', 'HSN 300490 · GST 5%']);
      expect(tester.takeException(), isNull);
    });
  });
}
