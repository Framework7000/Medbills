import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/supplier_account.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/stock_receipt.dart';
import 'package:nuskha_pms/presentation/accounts/supplier_dialogs.dart';
import 'package:nuskha_pms/presentation/purchases/bill_scan_screen.dart';
import 'package:nuskha_pms/presentation/sales/bill_history_screen.dart';
import 'package:nuskha_pms/presentation/sales/invoice_view.dart';
import 'package:nuskha_pms/presentation/widgets/charts.dart';
import 'package:nuskha_pms/state/providers.dart';

import '../support/fixtures.dart';

/// The live store keeps only the latest bills live; here just one.
class _Repository extends LocalPharmacyRepository {
  _Repository() : super(storeId: storeId, actor: _owner, seedDemoData: false);

  /// Stock receipts that worked; after [failAfter] of them saving the
  /// progress stops working (the internet drops).
  int received = 0;
  int? failAfter;

  @override
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300}) => super.watchRecentSales(limit: 1);

  @override
  Future<bool> receiveStock(StockReceipt receipt) async {
    final ok = await super.receiveStock(receipt);
    received++;
    return ok;
  }

  @override
  Future<void> updateBillScanDraft(String id, BillDraft draft) async {
    if (failAfter != null && received >= failAfter!) throw StateError('no internet');
    return super.updateBillScanDraft(id, draft);
  }
}

const _owner = Actor(uid: 'u', name: 'Owner', role: UserRole.owner);
const _user = AppUser(uid: 'u', name: 'Owner', email: '', storeId: storeId, role: UserRole.owner);

void main() {
  final dolo = medicine('dolo');
  final pan = medicine('pan', name: 'Pan 40', unitsPerPack: 10);
  late _Repository repo;

  Future<ProviderContainer> open(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        currentUserProvider.overrideWithValue(_user),
        clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
      ],
      child: MaterialApp(home: home),
    ));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  setUp(() async {
    repo = _Repository();
    await repo.receiveStock(receipt(dolo, supplierName: ''));
    await repo.receiveStock(receipt(pan, batchNumber: 'PAN1', supplierName: ''));
    repo.received = 0;
  });

  group('a scanned supplier bill', () {
    BillDraftLine line(String id, String batch) => BillDraftLine(
          rawText: id,
          medicineId: id,
          batchNumber: batch,
          expiryMonth: 12,
          expiryYear: DateTime.now().year + 2,
          packs: 2,
          ratePaise: 2400,
          mrpPaise: 3360,
          include: true,
        );
    final draft = BillDraft(supplierName: 'Shree', invoiceNumber: 'S1', lines: [line('dolo', 'NEW1'), line('pan', 'NEW2')]);

    Future<int> unitsOf(WidgetTester tester, String batch) async => (await tester.runAsync(() => repo.watchBatches().first))!
        .where((b) => b.batchNumber == batch)
        .fold<int>(0, (s, b) => s + b.quantity);

    testWidgets('open on two devices: a line one of them received is not received again', (tester) async {
      final scan = (await tester.runAsync(() => repo.createBillScan(draft: draft, ocrText: '')))!;
      await open(tester, BillReviewScreen(scanId: scan.id));
      expect(find.text('Receive 2 lines'), findsOneWidget);

      // The other computer receives the first line.
      await tester.runAsync(() => repo.updateBillScanDraft(
          scan.id, draft.copyWith(lines: [draft.lines.first.copyWith(received: true), draft.lines.last])));
      await tester.pumpAndSettle();
      expect(find.text('Received into stock'), findsOneWidget);
      await tester.tap(find.textContaining('Receive 1 line'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Receive'));
      await tester.pumpAndSettle();
      expect(repo.received, 1);
      expect(await unitsOf(tester, 'NEW1'), 0, reason: 'that was the other computer’s');
      expect(await unitsOf(tester, 'NEW2'), 20);
    });

    testWidgets('the internet dropping half way does not make received lines look new', (tester) async {
      final scan = (await tester.runAsync(() => repo.createBillScan(draft: draft, ocrText: '')))!;
      repo.failAfter = 1;
      await open(tester, BillReviewScreen(scanId: scan.id));
      await tester.tap(find.text('Receive 2 lines'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Receive'));
      await tester.pumpAndSettle();
      expect(repo.received, 2);
      expect(find.text('Received into stock'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Receive 2 lines'), findsNothing);
    });
  });

  testWidgets('a bill older than the latest ones is found, and shows at once that it was cancelled', (tester) async {
    Future<SaleInvoice> sell(String id, String batch, String customer) => repo.checkout(CheckoutRequest(
          lines: [CheckoutLineRequest(medicineId: id, batchId: '${id}_$batch', quantity: 1)],
          paymentMode: PaymentMode.cash,
          customerName: customer,
        ));
    final batches = (await tester.runAsync(() => repo.watchBatches().first))!;
    String number(String id) => batches.firstWhere((b) => b.medicineId == id).id.substring(id.length + 1);
    final old = (await tester.runAsync(() => sell('dolo', number('dolo'), 'Ramesh')))!;
    await tester.runAsync(() => sell('pan', number('pan'), 'Suresh'));

    final container = await open(tester, InvoiceScreen(saleId: old.id, initial: old));
    container.listen(recentSalesProvider, (_, _) {});
    await tester.pumpAndSettle();
    expect(container.read(recentSalesProvider).requireValue.map((s) => s.id), isNot(contains(old.id)));
    expect(find.text('CANCELLED'), findsNothing);
    await tester.runAsync(() => repo.cancelSale(old.id, 'Mistake'));
    await tester.pumpAndSettle();
    expect(find.text('CANCELLED'), findsOneWidget);
  });

  testWidgets('Bills: searching reaches the older bills too', (tester) async {
    await tester.runAsync(() async {
      final batches = await repo.watchBatches().first;
      for (var i = 0; i < 301; i++) {
        await repo.checkout(CheckoutRequest(
          lines: [CheckoutLineRequest(medicineId: 'dolo', batchId: batches.firstWhere((b) => b.medicineId == 'dolo').id, quantity: 1)],
          paymentMode: PaymentMode.cash,
          customerName: i == 0 ? 'Ramesh' : 'Someone',
        ));
        if (i % 140 == 139) await repo.receiveStock(receipt(dolo, supplierName: ''));
      }
    });
    final live = (await tester.runAsync(() => repo.salesBetween(DateTime(2000), DateTime(2100))))!.take(300).toList();
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        currentUserProvider.overrideWithValue(_user),
        recentSalesProvider.overrideWith((ref) => Stream.value(live)),
        clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
      ],
      child: const MaterialApp(home: BillHistoryScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-older')), findsNothing);
    await tester.enterText(find.byType(TextField), 'ramesh');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search-older')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ramesh'), findsOneWidget);
    expect(find.text('1 bill'), findsOneWidget);
  });

  testWidgets('adding a distributor who is already there does not wipe their details', (tester) async {
    await tester.runAsync(() => repo.saveDistributor(Distributor(
          id: Distributor.resolveId('Ankur Distributors', const []),
          storeId: storeId,
          name: 'Ankur Distributors',
          phone: '9826012345',
          createdAt: DateTime(2026),
        )));
    await open(tester, const Scaffold());
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
    container.listen(distributorsProvider, (_, _) {});
    await tester.pumpAndSettle();
    showDistributorDialog(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'ankur distributors');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already in the list'), findsOneWidget);
    expect((await tester.runAsync(() => repo.watchDistributors().first))!.single.phone, '9826012345');
  });

  testWidgets('the ring is drawn again when the split changes but the total does not', (tester) async {
    Widget chart(int cash, int upi) => MaterialApp(
          home: Scaffold(
            body: DonutChart(centerLabel: 'net', slices: [
              ChartSlice('Cash', cash, ChartColors.cash),
              ChartSlice('UPI', upi, ChartColors.upi),
            ]),
          ),
        );
    CustomPainter painter() => tester
        .widgetList<CustomPaint>(find.descendant(of: find.byType(DonutChart), matching: find.byType(CustomPaint)))
        .map((p) => p.painter)
        .nonNulls
        .single;
    await tester.pumpWidget(chart(100, 300));
    await tester.pumpAndSettle();
    final before = painter();
    await tester.pumpWidget(chart(300, 100));
    await tester.pumpAndSettle();
    expect(painter().shouldRepaint(before), isTrue);
    expect(before.shouldRepaint(before), isFalse);
  });
}
