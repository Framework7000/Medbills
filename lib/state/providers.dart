import 'dart:async' show Timer, unawaited;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_service.dart';
import '../data/direct_transactions.dart';
import '../data/firestore_pharmacy_repository.dart';
import '../data/live_parts.dart' show PartsMemory;
import '../data/local_pharmacy_repository.dart';
import '../data/pharmacy_repository.dart';
import '../data/repositories/global_catalogue_repository.dart';
import '../data/repositories/india_search.dart';
import '../domain/models/app_user.dart';
import '../domain/models/batch.dart';
import '../domain/models/bill_scan.dart';
import '../domain/models/customer_credit.dart';
import '../domain/models/medicine.dart';
import '../domain/models/purchase_record.dart';
import '../domain/models/sale_invoice.dart';
import '../domain/models/sale_return.dart';
import '../domain/models/scan_link.dart';
import '../domain/models/store_profile.dart';
import '../domain/models/supplier_account.dart';
import '../domain/services/known_customer.dart';
import '../domain/services/known_doctors.dart';
import '../domain/services/span_cache.dart';
import '../domain/services/sent_items.dart';
import '../domain/services/stock_summary.dart';
import '../domain/services/supplier_ledger.dart';
import '../platform/device_notes.dart';
import 'cart.dart';
import 'counter_bills.dart';

/// True when Firebase initialised and the app runs against the shared cloud
/// database; false for the demo build (web preview). Overridden in main().
final cloudModeProvider = Provider<bool>((ref) => false);

final authServiceProvider = Provider<AuthService>((ref) {
  if (ref.watch(cloudModeProvider)) {
    return FirebaseAuthService(FirebaseAuth.instance, FirebaseFirestore.instance);
  }
  return DemoAuthService();
});

final sessionProvider = StreamProvider<SessionState>((ref) {
  return ref.watch(authServiceProvider).watchSession();
});

final currentUserProvider = Provider<AppUser?>((ref) {
  final session = ref.watch(sessionProvider).valueOrNull;
  return session is SignedIn ? session.user : null;
});

/// Where saving through the SDK would hold the app up: on Windows. The other
/// devices save through the SDK.
final directTransactionsProvider = Provider<DirectTransactions?>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return null;
  ref.watch(currentUserProvider.select((user) => user?.uid)); // another user, another proof
  final way = DirectTransactions(
    project: Firebase.app().options.projectId,
    token: (fresh) async => FirebaseAuth.instance.currentUser?.getIdToken(fresh),
  );
  ref.onDispose(way.close);
  return way;
});

/// The backend for the signed-in user's store; null while signed out.
final repositoryProvider = Provider<PharmacyRepository?>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;
  final actor = Actor.of(user);
  final PharmacyRepository repo;
  if (ref.watch(cloudModeProvider)) {
    repo = FirestorePharmacyRepository(FirebaseFirestore.instance,
        storeId: user.storeId, actor: actor, cuts: const PartsMemory(), direct: ref.watch(directTransactionsProvider));
  } else {
    // Keep one demo store across role switches so the demo data persists.
    final demo = ref.watch(_demoRepositoryProvider);
    demo.actor = actor;
    return demo;
  }
  ref.onDispose(repo.dispose);
  return repo;
});

final _demoRepositoryProvider = Provider<LocalPharmacyRepository>((ref) {
  final repo = LocalPharmacyRepository(
    storeId: DemoAuthService.storeId,
    actor: const Actor(uid: 'demo-owner', name: 'Demo Owner', role: UserRole.owner),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

PharmacyRepository _repo(Ref ref) {
  final repo = ref.watch(repositoryProvider);
  if (repo == null) throw StateError('Not signed in');
  return repo;
}

final storeProvider = StreamProvider<StoreProfile>((ref) => _repo(ref).watchStore());

final medicinesProvider = StreamProvider<List<Medicine>>((ref) => _repo(ref).watchMedicines());

final batchesProvider = StreamProvider<List<Batch>>((ref) => _repo(ref).watchBatches());

/// How many of the latest bills every device follows live.
const liveBills = 300;

final recentSalesProvider = StreamProvider<List<SaleInvoice>>((ref) => _repo(ref).watchRecentSales(limit: liveBills));

/// How many of the latest stock receipts every device follows live.
const livePurchases = 1000;

final purchasesProvider =
    StreamProvider<List<PurchaseRecord>>((ref) => _repo(ref).watchRecentPurchases(limit: livePurchases));

/// The calendar day, moving on at midnight on a counter left open.
final todayProvider = Provider<DateTime>((ref) {
  final now = ref.watch(clockProvider).valueOrNull ?? DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Bills cancelled or edited since the app opened, whatever their own date:
/// the live list above only has the latest 300.
final _cancelledSalesProvider = StreamProvider<List<SaleInvoice>>((ref) => _repo(ref).watchSalesCancelledSince(_liveFrom()));
final _editedSalesProvider = StreamProvider<List<SaleInvoice>>((ref) => _repo(ref).watchSalesEditedSince(_liveFrom()));

/// Returns of the last 30 days, live, newest first.
final recentReturnsProvider = StreamProvider<List<SaleReturn>>(
    (ref) => _repo(ref).watchReturnsSince(startOfDay(DateTime.now().subtract(const Duration(days: returnsShownDays)))));

const returnsShownDays = 30;

/// A day before the app opened, in case another device's clock is behind.
DateTime _liveFrom() => startOfDay(DateTime.now().subtract(const Duration(days: 1)));

/// Bills and returns read so far, each stretch of time read once and kept
/// while this user is signed in. Whatever changes live is put in as well.
class StoreHistory {
  StoreHistory(PharmacyRepository repo)
      : sales = SpanCache(read: repo.readSales, idOf: (s) => s.id, dateOf: (s) => s.createdAt),
        returns = SpanCache(read: repo.readReturns, idOf: (r) => r.id, dateOf: (r) => r.createdAt),
        purchases = SpanCache(read: repo.readPurchases, idOf: (p) => p.id, dateOf: (p) => p.createdAt);

  final SpanCache<SaleInvoice> sales;
  final SpanCache<SaleReturn> returns;
  final SpanCache<PurchaseRecord> purchases;
}

final storeHistoryProvider = Provider<StoreHistory>((ref) {
  final history = StoreHistory(_repo(ref));
  void keepSales(AsyncValue<List<SaleInvoice>>? _, AsyncValue<List<SaleInvoice>> next) =>
      history.sales.put(next.valueOrNull ?? const []);
  ref.listen(recentSalesProvider, keepSales, fireImmediately: true);
  ref.listen(_cancelledSalesProvider, keepSales, fireImmediately: true);
  ref.listen(_editedSalesProvider, keepSales, fireImmediately: true);
  ref.listen(recentReturnsProvider, (_, next) => history.returns.put(next.valueOrNull ?? const []), fireImmediately: true);
  return history;
});

/// A stretch of time, [from] included, [to] not.
typedef Span = ({DateTime from, DateTime to});

/// [items] of a stretch of time; [complete] false when the internet was away
/// and some may be missing.
typedef HistoryPart<T> = ({List<T> items, bool complete});

final _salesReadProvider = FutureProvider.autoDispose
    .family<bool, Span>((ref, span) => ref.watch(storeHistoryProvider).sales.ensure(span.from, span.to));

final _returnsReadProvider = FutureProvider.autoDispose
    .family<bool, Span>((ref, span) => ref.watch(storeHistoryProvider).returns.ensure(span.from, span.to));

/// Every bill of a stretch of time, however long ago, kept up to date as
/// bills are made, cancelled, edited or returned on any device.
final salesInProvider = Provider.autoDispose.family<AsyncValue<HistoryPart<SaleInvoice>>, Span>((ref, span) {
  final sales = ref.watch(storeHistoryProvider).sales;
  for (final live in [recentSalesProvider, _cancelledSalesProvider, _editedSalesProvider]) {
    sales.put(ref.watch(live).valueOrNull ?? const []);
  }
  return ref
      .watch(_salesReadProvider(span))
      .whenData((complete) => (items: sales.between(span.from, span.to), complete: complete));
});

/// Every return of a stretch of time, with or without its bill, live.
final returnsInProvider = Provider.autoDispose.family<AsyncValue<HistoryPart<SaleReturn>>, Span>((ref, span) {
  final returns = ref.watch(storeHistoryProvider).returns;
  returns.put(ref.watch(recentReturnsProvider).valueOrNull ?? const []);
  return ref
      .watch(_returnsReadProvider(span))
      .whenData((complete) => (items: returns.between(span.from, span.to), complete: complete));
});

final _purchasesReadProvider = FutureProvider.autoDispose
    .family<bool, Span>((ref, span) => ref.watch(storeHistoryProvider).purchases.ensure(span.from, span.to));

/// Every stock receipt of a stretch of time. The latest [livePurchases] are
/// followed live already; only a period that reaches further back is read.
final purchasesInProvider = Provider.autoDispose.family<AsyncValue<HistoryPart<PurchaseRecord>>, Span>((ref, span) {
  final latest = ref.watch(purchasesProvider);
  if (!latest.hasValue) {
    return latest.hasError ? AsyncValue.error(latest.error!, latest.stackTrace!) : const AsyncValue.loading();
  }
  final live = latest.requireValue;
  final purchases = ref.watch(storeHistoryProvider).purchases..put(live);
  if (live.length < livePurchases || live.last.createdAt.isBefore(span.from)) {
    return AsyncValue.data((items: purchases.between(span.from, span.to), complete: true));
  }
  return ref
      .watch(_purchasesReadProvider(span))
      .whenData((complete) => (items: purchases.between(span.from, span.to), complete: complete));
});

/// From the first bill ever to the end of tomorrow (a clock a little ahead).
final allTimeProvider = Provider<Span>((ref) {
  final today = ref.watch(todayProvider);
  return (from: DateTime(2000), to: DateTime(today.year, today.month, today.day + 2));
});

/// Reads [span] again from the store (a Refresh or Try again button).
void refreshHistory(WidgetRef ref, Span span) {
  ref.read(storeHistoryProvider)
    ..sales.forget(span.from, span.to)
    ..returns.forget(span.from, span.to)
    ..purchases.forget(span.from, span.to);
  ref
    ..invalidate(_salesReadProvider(span))
    ..invalidate(_returnsReadProvider(span))
    ..invalidate(_purchasesReadProvider(span));
}

/// One bill, live, however old.
final saleProvider =
    StreamProvider.autoDispose.family<SaleInvoice?, String>((ref, id) => _repo(ref).watchSale(id));

/// The bills of a mobile number from before the latest [liveBills], read
/// once while the app is open.
final _olderBillsOfProvider =
    FutureProvider.family<List<SaleInvoice>, String>((ref, mobile) => _repo(ref).salesOfMobile(mobile));

/// Who a mobile number (ten digits) belongs to, from the bills made for it;
/// null while looking and for someone new. The bills already on this device
/// answer first: only a customer not among them is looked up in the store.
final knownCustomerProvider = Provider.autoDispose.family<KnownCustomer?, String>((ref, mobile) {
  final recent = ref.watch(recentSalesProvider).valueOrNull;
  if (recent == null) return null;
  return KnownCustomer.from(KnownCustomer.billsOf(recent, mobile)) ??
      KnownCustomer.from(ref.watch(_olderBillsOfProvider(mobile)).valueOrNull ?? const []);
});

/// The doctors on the latest prescriptions, offered while one is typed.
final knownDoctorsProvider = Provider.autoDispose<List<Doctor>>(
    (ref) => KnownDoctors.from(ref.watch(recentSalesProvider).valueOrNull ?? const []));

/// Every stock receipt of one medicine, however old: read once, with stock
/// received since laid over it.
final _oldPurchasesOfProvider =
    FutureProvider.family<List<PurchaseRecord>, String>((ref, medicineId) => _repo(ref).purchasesOf(medicineId));

final purchasesOfProvider = Provider.family<AsyncValue<List<PurchaseRecord>>, String>((ref, medicineId) {
  final live = ref.watch(purchasesProvider).valueOrNull ?? const <PurchaseRecord>[];
  return ref.watch(_oldPurchasesOfProvider(medicineId)).whenData((old) {
    final byId = {
      for (final p in old) p.id: p,
      for (final p in live)
        if (p.medicineId == medicineId) p.id: p,
    };
    return byId.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  });
});

/// Reads one medicine's receipts again (a Try again button).
void refreshPurchasesOf(WidgetRef ref, String medicineId) => ref.invalidate(_oldPurchasesOfProvider(medicineId));

final customersProvider = StreamProvider<List<CustomerCredit>>((ref) => _repo(ref).watchCustomers());

final ledgerProvider = StreamProvider.family<List<CreditLedgerEntry>, String>(
  (ref, customerId) => _repo(ref).watchLedger(customerId),
);

final distributorsProvider = StreamProvider<List<Distributor>>((ref) => _repo(ref).watchDistributors());

final supplierBillsProvider = StreamProvider<List<SupplierBill>>((ref) => _repo(ref).watchSupplierBills());

final supplierPaymentsProvider = StreamProvider<List<SupplierPayment>>((ref) => _repo(ref).watchSupplierPayments());

/// What is owed to each distributor, rebuilt on any bill or payment change.
final supplierLedgerProvider = Provider<AsyncValue<SupplierLedger>>((ref) {
  final d = ref.watch(distributorsProvider);
  final b = ref.watch(supplierBillsProvider);
  final p = ref.watch(supplierPaymentsProvider);
  for (final v in [d, b, p]) {
    if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace ?? StackTrace.current);
  }
  if (!d.hasValue || !b.hasValue || !p.hasValue) return const AsyncValue.loading();
  return AsyncValue.data(SupplierLedger.build(distributors: d.value!, bills: b.value!, payments: p.value!));
});

final billScansProvider = StreamProvider<List<BillScan>>((ref) => _repo(ref).watchBillScans());

/// Billing counters currently accepting scans from phones.
final stationsProvider = StreamProvider<List<ScanStation>>((ref) => _repo(ref).watchStations());

/// Every scan this device/user has sent — powers the "not delivered" list.
final sentScansProvider = StreamProvider<List<ScanEvent>>((ref) {
  final repo = _repo(ref);
  return repo.watchSentScans(repo.actor.uid);
});

/// The supplier bills photographed last, for the phone that sent them (the
/// counter follows more of them: [billScansProvider]).
final _latestBillScansProvider = StreamProvider.autoDispose<List<BillScan>>((ref) => _repo(ref).watchBillScans(limit: 6));

/// What this user sent to the counter today, the latest first.
final sentTodayProvider = Provider.autoDispose<List<SentItem>>((ref) {
  final uid = ref.watch(currentUserProvider)?.uid;
  return SentItem.today(
    scans: ref.watch(sentScansProvider).valueOrNull ?? const [],
    bills: (ref.watch(_latestBillScansProvider).valueOrNull ?? const []).where((b) => b.createdBy == uid),
    medicines: ref.watch(medicinesProvider).valueOrNull ?? const [],
    now: ref.watch(clockProvider).valueOrNull ?? DateTime.now(),
  );
});

/// Ticks once a minute so expiry status stays current on a counter that
/// is left open all day.
final clockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream<DateTime>.periodic(const Duration(minutes: 1), (_) => DateTime.now());
});

/// The stock as it was before the last change (see [StockSummary.index]).
class _LastStock {
  Map<String, StockSummary>? index;
}

final _lastStockProvider = Provider<_LastStock>((ref) => _LastStock());

/// Stock per medicine id, by name, rebuilt whenever medicines or batches
/// change, and at midnight, when a batch may have expired.
final stockIndexProvider = Provider<AsyncValue<Map<String, StockSummary>>>((ref) {
  final medicines = ref.watch(medicinesProvider);
  final batches = ref.watch(batchesProvider);
  ref.watch(todayProvider);
  final now = ref.read(clockProvider).valueOrNull ?? DateTime.now();
  if (medicines.hasError) return AsyncValue.error(medicines.error!, medicines.stackTrace!);
  if (batches.hasError) return AsyncValue.error(batches.error!, batches.stackTrace!);
  if (!medicines.hasValue || !batches.hasValue) return const AsyncValue.loading();
  final last = ref.watch(_lastStockProvider);
  return AsyncValue.data(last.index = StockSummary.index(medicines.value!, batches.value!, now, before: last.index));
});

/// What the counter should look after on the shelves: how many medicines are
/// low or out of stock.
final stockAlertsProvider = Provider<int>((ref) =>
    ref.watch(stockIndexProvider).valueOrNull?.values.where((s) => s.isLowStock || s.isOutOfStock).length ?? 0);

/// What the stock on the shelves is worth just now.
final stockValueProvider = Provider<InventoryValue>(
    (ref) => InventoryValue.of(ref.watch(stockIndexProvider).valueOrNull?.values ?? const <StockSummary>[]));

final catalogueProvider = Provider<GlobalCatalogueRepository>((ref) => GlobalCatalogueRepository());

/// Every medicine in India (≈2.46 lakh, bundled with the app), loaded in the
/// background the first time something needs it. Null if it couldn't load —
/// the store's own medicines and the checked catalogue still work.
final indiaSearchProvider = FutureProvider.autoDispose<IndiaSearch?>((ref) async {
  // It takes a moment to read and some room to keep: it stays for a while
  // after the last look.
  final kept = ref.keepAlive();
  Timer? unused;
  ref
    ..onCancel(() => unused = Timer(const Duration(minutes: 5), kept.close))
    ..onResume(() => unused?.cancel())
    ..onDispose(() => unused?.cancel());
  try {
    final gz = await rootBundle.load('assets/catalogue/india.tsv.gz');
    final aliases = await rootBundle.loadString('assets/catalogue/aliases.tsv');
    final search = await IndiaSearch.open(gz.buffer.asUint8List(gz.offsetInBytes, gz.lengthInBytes), aliases);
    ref.onDispose(search.close);
    return search;
  } catch (_) {
    return null;
  }
});

/// The medicine a brand printed on a pack names, from that list.
final indiaBrandProvider = FutureProvider.autoDispose
    .family<CatalogueEntry?, String>((ref, brand) async => (await ref.watch(indiaSearchProvider.future))?.byBrand(brand));

/// Where this device keeps its unfinished bills; null keeps none (the demo,
/// whose stock is new every time it opens).
final deviceNotesProvider = Provider<DeviceNotes?>((ref) => ref.watch(cloudModeProvider) ? DeviceNotes() : null);

/// This device's bill in progress. Not shared: each counter has its own.
/// Each signed-in user has their own too, and finds it again after a restart.
final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) {
  final who = ref.watch(currentUserProvider.select((u) => u == null ? null : (u.storeId, u.uid)));
  final notes = ref.watch(deviceNotesProvider);
  final cart = CartNotifier();
  if (who != null && notes != null) unawaited(keepBill(cart, KeptNote(notes, 'bill-${who.$1}-${who.$2}')));
  return cart;
});

/// Bills put on hold on this counter, whoever is signed in.
final heldBillsProvider = StateNotifierProvider<HeldBills, List<HeldBill>>((ref) {
  final store = ref.watch(currentUserProvider.select((u) => u?.storeId));
  final notes = ref.watch(deviceNotesProvider);
  return HeldBills(store == null || notes == null ? null : KeptNote(notes, 'held-$store'));
});
