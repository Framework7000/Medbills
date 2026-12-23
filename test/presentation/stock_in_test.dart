import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/models/supplier_account.dart';
import 'package:nuskha_pms/platform/device_notes.dart';
import 'package:nuskha_pms/presentation/purchases/bill_scan_screen.dart';
import 'package:nuskha_pms/presentation/purchases/purchases_screen.dart';
import 'package:nuskha_pms/presentation/sales/returns_screen.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';
import '../support/lossy_repository.dart';

/// Stock coming in, by hand and from a scanned bill, and medicines handed
/// back: whatever the internet does, everything is taken in once.
void main() {
  final dolo = medicine('dolo');
  final pan = medicine('pan', name: 'Pan 40', unitsPerPack: 10);
  late LossyRepository repo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 350));
    }
  }

  Future<ProviderContainer> open(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1600);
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
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  Future<int> unitsOf(WidgetTester tester, String id, [String? batch]) async =>
      (await tester.runAsync(() => repo.watchBatches().first))!
          .where((b) => b.medicineId == id && (batch == null || b.batchNumber == batch))
          .fold<int>(0, (sum, b) => sum + b.quantity);

  setUp(() async {
    repo = LossyRepository();
    await repo.receiveStock(receipt(dolo));
    await repo.receiveStock(receipt(pan, batchNumber: 'PAN1', costPaise: 11160, mrpPaise: 15500));
  });

  group('Purchases, by hand', () {
    Finder field(String label) => find.widgetWithText(TextFormField, label);
    String text(WidgetTester tester, String label) => tester.widget<TextFormField>(field(label)).controller!.text;

    Future<void> fill(WidgetTester tester, {String batch = 'NEW1', String packs = '4'}) async {
      await tester.tap(find.widgetWithText(ActionChip, 'Dolo 650'));
      await settle(tester);
      await tester.enterText(field('Batch number (as printed)'), batch);
      await tester.enterText(field('Paid packs (×15)'), packs);
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await settle(tester);
      await tester.tap(find.text('12 Dec').last);
      await settle(tester);
    }

    Future<void> receive(WidgetTester tester) async {
      final button = find.widgetWithText(FilledButton, 'Receive stock');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settle(tester);
    }

    testWidgets('another medicine: the rate and MRP of the one before do not stay', (tester) async {
      await open(tester, const PurchasesScreen());
      await tester.tap(find.widgetWithText(ActionChip, 'Dolo 650'));
      await settle(tester);
      expect((text(tester, 'Rate ₹/pack'), text(tester, 'MRP ₹/pack')), ('24.00', '33.60'));
      await tester.tap(find.widgetWithText(ActionChip, 'Pan 40'));
      await settle(tester);
      expect((text(tester, 'Rate ₹/pack'), text(tester, 'MRP ₹/pack')), ('111.60', '155.00'));
    });

    testWidgets('the internet drops before the answer: pressed again, it is taken in once', (tester) async {
      await open(tester, const PurchasesScreen());
      await fill(tester);
      repo.lostReceipts = 1;
      await receive(tester);
      expect(find.textContaining('Can\'t reach the server'), findsOneWidget);
      expect(text(tester, 'Paid packs (×15)'), '4', reason: 'nothing to type again');
      await receive(tester);
      expect(find.textContaining('Received 4 × 15 of Dolo 650'), findsOneWidget);
      expect(await unitsOf(tester, 'dolo', 'NEW1'), 60);
      expect(text(tester, 'Batch number (as printed)'), '');

      // The next entry is a new one, though it is the same again.
      await fill(tester);
      await receive(tester);
      expect(await unitsOf(tester, 'dolo', 'NEW1'), 120);
    });

    testWidgets('changed in between: it says what is in stock already, and is ready for the next', (tester) async {
      await open(tester, const PurchasesScreen());
      await fill(tester);
      repo.lostReceipts = 1;
      await receive(tester);
      await tester.enterText(field('Paid packs (×15)'), '5');
      await receive(tester);
      expect(find.textContaining('Already'), findsOneWidget);
      expect(await unitsOf(tester, 'dolo', 'NEW1'), 60);
      expect(text(tester, 'Batch number (as printed)'), '');
      expect(find.text('Choose medicine'), findsOneWidget);
    });
  });

  group('A scanned supplier bill', () {
    BillDraftLine line(String id, String batch, {num packs = 2}) => BillDraftLine(
          rawText: id,
          medicineId: id,
          medicineName: id,
          batchNumber: batch,
          expiryMonth: 12,
          expiryYear: DateTime.now().year + 2,
          packs: packs,
          ratePaise: 2400,
          mrpPaise: 3360,
        );
    final draft = BillDraft(
        supplierName: 'Shree', invoiceNumber: 'S1', payment: 'cash', lines: [line('dolo', 'NEW1'), line('pan', 'NEW2')]);

    Future<String> review(WidgetTester tester, [BillDraft? of]) async {
      final scan = (await tester.runAsync(() => repo.createBillScan(draft: of ?? draft, ocrText: '')))!;
      await open(tester, BillReviewScreen(scanId: scan.id));
      return scan.id;
    }

    Future<void> receive(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Receive'));
      await settle(tester);
    }

    testWidgets('paid in cash stays so when the supplier\'s details are corrected', (tester) async {
      final id = await review(tester);
      await tester.tap(find.text('Shree').first);
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Bill number'), 'S2');
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await settle(tester);
      await receive(tester, 'Receive 2 lines');
      final saved = (await tester.runAsync(() => repo.watchBillScans().first))!.firstWhere((s) => s.id == id);
      expect((saved.draft.invoiceNumber, saved.draft.payment), ('S2', 'cash'));
      final bill = (await tester.runAsync(() => repo.watchSupplierBills().first))!.firstWhere((b) => b.billNumber == 'S2');
      expect(bill.payment, PurchasePayment.cash);
    });

    testWidgets('the answers get lost: received again, every line is in stock once', (tester) async {
      final id = await review(tester);
      repo.lostReceipts = 2;
      await receive(tester, 'Receive 2 lines');
      expect(find.textContaining('Received 0; 2 need attention.'), findsOneWidget);
      expect(find.text('Received into stock'), findsNothing);
      await receive(tester, 'Receive 2 lines');
      expect(find.text('Received into stock'), findsNWidgets(2));
      expect(await unitsOf(tester, 'dolo', 'NEW1'), 30);
      expect(await unitsOf(tester, 'pan', 'NEW2'), 20);
      final saved = (await tester.runAsync(() => repo.watchBillScans().first))!.firstWhere((s) => s.id == id);
      expect(saved.status, BillScanStatus.received);
    });

    testWidgets('a line changed after that is in stock as it was, and says so', (tester) async {
      final id = await review(tester);
      repo.lostReceipts = 1;
      await receive(tester, 'Receive 2 lines');
      expect(find.textContaining('Received 1; 1 need attention.'), findsOneWidget);
      // Another number of packs for the line that is in stock already.
      final now = (await tester.runAsync(() => repo.watchBillScans().first))!.firstWhere((s) => s.id == id).draft;
      await tester.runAsync(
          () => repo.updateBillScanDraft(id, now.copyWith(lines: [line('dolo', 'NEW1', packs: 9), now.lines.last])));
      await settle(tester);
      await receive(tester, 'Receive 1 line');
      expect(await unitsOf(tester, 'dolo', 'NEW1'), 30);
      expect(find.text('Received into stock'), findsNWidgets(2));
      expect(find.textContaining('Already'), findsWidgets);
    });
  });

  testWidgets('a medicine handed back without a bill: tried again, it is taken back once', (tester) async {
    await open(tester, const ReturnsScreen());
    await tester.tap(find.byKey(const ValueKey('return-medicine')));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'pan');
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Pan 40')));
    await settle(tester);
    repo.lostReturns = 1;
    await tester.tap(find.byKey(const ValueKey('return-done')));
    await settle(tester);
    expect(find.text('Not saved yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    await settle(tester);
    expect(find.textContaining('Returned. Give back ₹155.00 (Cash)'), findsOneWidget);
    expect(await unitsOf(tester, 'pan'), 110);
    final returns = (await tester.runAsync(() => repo.watchReturnsSince(DateTime(2020)).first))!;
    expect(returns.single.refundMode, RefundMode.cash);
  });
}
