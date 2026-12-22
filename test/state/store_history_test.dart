import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/loose_return.dart';
import 'package:nuskha_pms/state/providers.dart';

import '../support/fixtures.dart';

/// The demo store, counting how often the whole past is read (each read
/// costs one Firestore read per bill on the live store).
class _CountingRepository extends LocalPharmacyRepository {
  _CountingRepository()
      : super(
            storeId: storeId,
            actor: const Actor(uid: 'u', name: 'Owner', role: UserRole.owner),
            seedDemoData: false);

  final saleReads = <(DateTime, DateTime)>[];
  final returnReads = <(DateTime, DateTime)>[];
  bool online = true;

  /// Only the latest few bills are live, as on the real store.
  static const live = 3;

  @override
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300}) => super.watchRecentSales(limit: live);

  @override
  Future<HistoryPage<SaleInvoice>> readSales(DateTime from, DateTime to) async {
    saleReads.add((from, to));
    return (items: (await super.readSales(from, to)).items, fromServer: online);
  }

  @override
  Future<HistoryPage<SaleReturn>> readReturns(DateTime from, DateTime to) async {
    returnReads.add((from, to));
    return super.readReturns(from, to);
  }
}

void main() {
  final dolo = medicine('dolo');
  final batchId = receipt(dolo).batchId;
  late _CountingRepository repo;
  late ProviderContainer container;
  late Span today;

  Future<SaleInvoice> sell(int units) => repo.checkout(CheckoutRequest(
        lines: [CheckoutLineRequest(medicineId: 'dolo', batchId: batchId, quantity: units)],
        paymentMode: PaymentMode.cash,
      ));

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  setUp(() async {
    repo = _CountingRepository();
    await repo.receiveStock(receipt(dolo, packs: 100));
    final now = DateTime.now();
    today = (from: DateTime(now.year, now.month, now.day), to: DateTime(now.year, now.month, now.day + 2));
    container = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(container.dispose);
  });

  test('new, cancelled, edited and returned bills show at once without reading the past again', () async {
    final bills = [for (var i = 0; i < 8; i++) await sell(1)];
    final sales = container.listen(salesInProvider(today), (_, _) {});
    final returns = container.listen(returnsInProvider(today), (_, _) {});
    await settle();
    expect(sales.read().requireValue.items, hasLength(8), reason: 'older ones too, not only the latest live ones');
    expect(sales.read().requireValue.complete, isTrue);
    expect(repo.saleReads, hasLength(1));

    await sell(2);
    await settle();
    expect(sales.read().requireValue.items, hasLength(9));

    // The oldest bill is far outside the latest ones that are live.
    await repo.cancelSale(bills.first.id, 'Mistake');
    await settle();
    expect(sales.read().requireValue.items.firstWhere((s) => s.id == bills.first.id).isCancelled, isTrue);

    final corrected = await repo.editSale(
        bills[1].id,
        CheckoutRequest(
          lines: [CheckoutLineRequest(medicineId: 'dolo', batchId: batchId, quantity: 5)],
          paymentMode: PaymentMode.cash,
        ));
    await settle();
    final now = sales.read().requireValue.items;
    expect(now.where((s) => s.id == corrected.id), hasLength(1));
    expect(now.firstWhere((s) => s.id == bills[1].id).isReplaced, isTrue);

    // Handed back without a bill: no bill changes, but the day's money does.
    final batch = (await repo.watchBatches().first).firstWhere((b) => b.id == batchId);
    await repo.returnMedicines(
        lines: [LooseReturn.line(medicine: dolo, batch: batch, units: 15)], refundMode: RefundMode.cash);
    await settle();
    expect(returns.read().requireValue.items, hasLength(1));

    expect(repo.saleReads, hasLength(1), reason: 'one read, however many bills are made after it');
    expect(repo.returnReads, hasLength(1));
  });

  test('read without internet: shown as maybe incomplete until read again', () async {
    await sell(1);
    repo.online = false;
    final sales = container.listen(salesInProvider(today), (_, _) {});
    await settle();
    expect(sales.read().requireValue.complete, isFalse);
    expect(sales.read().requireValue.items, hasLength(1));
  });
}
