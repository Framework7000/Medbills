import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/batch.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/scan_link.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/presentation/billing/billing_screen.dart';
import 'package:nuskha_pms/state/cart.dart';
import 'package:nuskha_pms/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

/// The counter while the internet is slow: saving a bill and loading the
/// stock take as long as the test says.
class _SlowRepository extends LocalPharmacyRepository {
  _SlowRepository()
      : super(
            storeId: storeId,
            actor: const Actor(uid: 'u', name: 'Yash', role: UserRole.owner),
            seedDemoData: false);

  Completer<void>? saving;
  Completer<void>? loading;

  @override
  Future<SaleInvoice> checkout(CheckoutRequest request) async {
    await saving?.future;
    return super.checkout(request);
  }

  @override
  Stream<List<Batch>> watchBatches() async* {
    await loading?.future;
    yield* super.watchBatches();
  }
}

void main() {
  final dolo = medicine('dolo');
  final pan = medicine('pan', name: 'Pan 40', unitsPerPack: 10);
  late _SlowRepository repo;

  Future<ProviderContainer> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
      ],
      child: const MaterialApp(home: BillingScreen()),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(seconds: 1));
    return ProviderScope.containerOf(tester.element(find.byType(BillingScreen)));
  }

  Future<ScanEvent> scan(WidgetTester tester, String medicineId) async {
    final station = (await tester.runAsync(() => repo.watchStations().first))!.single;
    final event = ScanEvent(
      id: repo.newId(),
      storeId: storeId,
      stationId: station.id,
      rawBarcode: medicineId,
      medicineId: medicineId,
      deviceLabel: 'Phone',
      createdBy: 'phone',
      createdByName: 'Aryan',
      scannedAt: DateTime.now(),
    );
    await tester.runAsync(() => repo.sendScan(event));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 400));
    return event;
  }

  Future<void> onWindows(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  setUp(() async {
    repo = _SlowRepository();
    await repo.receiveStock(receipt(dolo));
    await repo.receiveStock(receipt(pan, batchNumber: 'PAN1'));
  });

  testWidgets('a scan that comes while the bill is being saved goes on the next bill, not lost', (tester) => onWindows(() async {
        final container = await open(tester);
        await scan(tester, 'dolo');
        expect(container.read(cartProvider).lines.single.medicineId, 'dolo');

        repo.saving = Completer<void>();
        await tester.tap(find.widgetWithText(FilledButton, 'Complete sale'));
        await tester.pump();
        final late = await scan(tester, 'pan');
        expect(container.read(cartProvider).lines.single.medicineId, 'dolo', reason: 'it waits until the bill is saved');

        repo.saving!.complete();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(seconds: 1));
        final sale = (await tester.runAsync(() => repo.watchRecentSales().first))!.single;
        expect(sale.lines.single.medicineId, 'dolo');
        expect(container.read(cartProvider).lines.single.medicineId, 'pan');

        // Undone on the phone: it comes off the new bill again.
        await tester.runAsync(() => repo.markScanCancelled(late.id));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(seconds: 1));
        expect(container.read(cartProvider).lines, isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      }));

  testWidgets('a scan that comes before the stock has loaded is billed, not called unknown', (tester) => onWindows(() async {
        repo.loading = Completer<void>();
        final container = await open(tester);
        final event = await scan(tester, 'dolo');
        expect(container.read(cartProvider).lines, isEmpty);
        final waiting = (await tester.runAsync(() => repo.watchScansFor(event.stationId).first))!.single;
        expect(waiting.done, isFalse);

        repo.loading!.complete();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(seconds: 1));
        expect(container.read(cartProvider).lines.single.medicineId, 'dolo');
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      }));

  test('finishing a bill leaves only what was added after it was sent for saving', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cart = container.read(cartProvider.notifier);
    CartState now() => container.read(cartProvider);
    final batches = {
      for (final m in [dolo, pan]) m.id: batch(m.id, '${m.id}-1', expiry: DateTime(2099, 1, 31)),
    };
    cart.addMedicine(dolo, [batches['dolo']!], 15);
    final saved = now();
    cart.addMedicine(dolo, [batches['dolo']!], 5); // the same strip, five more
    cart.addMedicine(pan, [batches['pan']!], 10);
    expect(cart.finish(saved), 2);
    expect(now().lines.map((l) => (l.medicineId, l.quantity)), [('dolo', 5), ('pan', 10)]);
    expect(cart.finish(now()), 0);
    expect(now().hasAnything, isFalse);
  });
}
