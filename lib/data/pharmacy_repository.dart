import '../domain/services/batch_correction.dart';
import '../domain/models/app_user.dart';
import 'dart:typed_data';

import '../domain/models/batch.dart';
import '../domain/models/bill_scan.dart';
import '../domain/models/customer_credit.dart';
import '../domain/models/medicine.dart';
import '../domain/models/purchase_record.dart';
import '../domain/models/sale_invoice.dart';
import '../domain/models/scan_link.dart';
import '../domain/models/sale_return.dart';
import '../domain/models/store_profile.dart';
import '../domain/models/supplier_account.dart';
import '../domain/services/checkout_engine.dart';
import '../domain/services/stock_adjustment.dart';
import '../domain/services/stock_receipt.dart';

/// Who is performing an operation — recorded on every write.
class Actor {
  final String uid;
  final String name;
  final UserRole role;

  const Actor({required this.uid, required this.name, required this.role});

  factory Actor.of(AppUser user) => Actor(uid: user.uid, name: user.name, role: user.role);
}

/// An operation the signed-in role isn't allowed to perform. The Firestore
/// security rules enforce the same thing server-side; this check just gives
/// a clear message instead of a generic permission-denied error.
class NotPermittedException implements Exception {
  final String message;
  const NotPermittedException(this.message);

  @override
  String toString() => message;
}

/// A business-rule failure the user can fix (bad input, stale data).
class OperationException implements Exception {
  final List<String> problems;
  const OperationException(this.problems);

  @override
  String toString() => problems.join('\n');
}

/// An earlier try got through without its answer, and what is being saved
/// now is not the same: the message says what is on record. Trying again
/// can't change that.
class AlreadySavedException extends OperationException {
  AlreadySavedException(String saved) : super([saved]);
}

/// Everything the app reads and writes for one store. Implementations:
/// [FirestorePharmacyRepository] (shared by every device, real-time) and
/// [LocalPharmacyRepository] (in-memory demo, used by the web preview and tests).
abstract class PharmacyRepository {
  String get storeId;
  Actor get actor;

  /// True when backed by the shared cloud database.
  bool get isShared;

  Stream<StoreProfile> watchStore();
  Stream<List<Medicine>> watchMedicines();
  Stream<List<Batch>> watchBatches();
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300});
  Future<List<SaleInvoice>> salesBetween(DateTime from, DateTime to);

  /// [salesBetween], saying also whether the answer came from the server.
  /// Offline it comes from what this device happens to have kept, which may
  /// not be every bill.
  Future<HistoryPage<SaleInvoice>> readSales(DateTime from, DateTime to);

  /// Every bill made for a mobile number, however it was typed then
  /// ("98765 43210", "+919876543210"), newest first.
  Future<List<SaleInvoice>> salesOfMobile(String mobile);

  /// One bill, live, however old it is. Null if there is no such bill.
  Stream<SaleInvoice?> watchSale(String saleId);

  /// Bills cancelled (or replaced by an edit) from [since] on, live. A bill
  /// made long ago can change today, so this isn't the bill's own date.
  Stream<List<SaleInvoice>> watchSalesCancelledSince(DateTime since);

  /// The corrected copies of bills edited from [since] on, live (they keep
  /// the old bill's date).
  Stream<List<SaleInvoice>> watchSalesEditedSince(DateTime since);

  /// Every stock receipt of one medicine, however old, newest first.
  Future<List<PurchaseRecord>> purchasesOf(String medicineId);

  /// Every stock receipt entered in [from, to), newest first.
  Future<HistoryPage<PurchaseRecord>> readPurchases(DateTime from, DateTime to);

  Stream<List<PurchaseRecord>> watchRecentPurchases({int limit = 200});
  Stream<List<CustomerCredit>> watchCustomers();
  Stream<List<CreditLedgerEntry>> watchLedger(String customerId);

  /// Atomically validates the bill against current stock, decrements the
  /// batches, issues the next invoice number, and records the sale (plus the
  /// credit-ledger entry for udhaar sales). Throws [CheckoutException].
  ///
  /// Asking again with the same [CheckoutRequest.saleId] returns the sale
  /// that is on record. The same holds for a receipt's [StockReceipt.id] and
  /// the `id` of a return: what was saved once is never saved twice.
  Future<SaleInvoice> checkout(CheckoutRequest request);

  /// Marks a sale cancelled with a reason, returns its stock, reverses any
  /// credit, and writes an audit entry. Managers only.
  Future<void> cancelSale(String saleId, String reason);

  /// Changes a completed bill, all at once: the old bill's stock goes back,
  /// the corrected bill is checked against stock and saved under the same
  /// invoice number and date, the old bill is kept (cancelled, marked
  /// "edited") as the record of what it said, and any udhaar is moved from
  /// the old amount to the new. Managers only; not for bills with returns.
  Future<SaleInvoice> editSale(String saleId, CheckoutRequest request);

  /// Records a supplier delivery: creates the medicine if it's new to the
  /// store, creates or tops up the batch, and logs the purchase. Managers only.
  /// With a supplier name it also adds the cost to that supplier's bill
  /// (cash or credit) in Purchase & Payment; returns false if only the stock
  /// could be saved (the bill part was refused, e.g. rules not yet published).
  Future<bool> receiveStock(StockReceipt receipt);

  /// A customer returning medicines from a bill: puts them back in stock,
  /// records the refund (cash, UPI, or less udhaar) on today's figures, and
  /// notes the returned units on the bill. Managers only.
  Future<SaleReturn> returnSaleItems({
    required String saleId,
    required Map<int, int> units,
    required RefundMode refundMode,
    String reason = '',
    String? id,
  });

  /// Medicines brought back without their bill, or handed back while a new
  /// bill is made ([saleId] / [invoiceNumber] of that bill: its refunded
  /// amount goes up, so the bill shows what the customer actually paid).
  /// Each line goes back to its batch; the refund is on today's figures.
  /// Managers only; cash or UPI.
  Future<SaleReturn> returnMedicines({
    required List<ReturnLine> lines,
    required RefundMode refundMode,
    String saleId = '',
    String invoiceNumber = '',
    String customerName = '',
    String reason = '',
    String? id,
  });

  Future<List<SaleReturn>> returnsBetween(DateTime from, DateTime to);

  /// [returnsBetween], saying also whether the answer came from the server.
  Future<HistoryPage<SaleReturn>> readReturns(DateTime from, DateTime to);

  /// Returns taken from [since] on, live, newest first.
  Stream<List<SaleReturn>> watchReturnsSince(DateTime since);
  Stream<List<SaleReturn>> watchReturnsFor(String saleId);

  /// Sets a batch's stock to a counted figure (empty it, more, less), with
  /// the reason in the audit trail. Managers only.
  Future<void> adjustBatchStock(String batchId, StockAdjustment adjustment);

  // ---------------------------------------- distributors, purchase & payment

  Stream<List<Distributor>> watchDistributors();
  Stream<List<SupplierBill>> watchSupplierBills();
  Stream<List<SupplierPayment>> watchSupplierPayments();

  /// Adds or edits a distributor. Managers only.
  Future<void> saveDistributor(Distributor distributor);

  /// Adds or edits a supplier bill (also old bills owed from before).
  /// Never deleted — set [SupplierBill.cancelled]. Managers only.
  Future<void> saveSupplierBill(SupplierBill bill);

  /// Adds or edits a payment to a distributor or MR. Managers only.
  Future<void> saveSupplierPayment(SupplierPayment payment);

  /// Creates or updates a medicine master record. Managers only. Given what
  /// it [was] when it was opened, only what changed since is written, so two
  /// people can correct the same medicine at once.
  Future<void> saveMedicine(Medicine medicine, {Medicine? was});

  /// A fresh id for a medicine that isn't in the master catalogue.
  String newMedicineId();

  Future<void> setBatchBlocked(String batchId, bool blocked);

  /// Corrects how many units one pack holds (e.g. a syrup stored as 60 per
  /// bottle → 1) and converts every batch's stock and the reorder level so
  /// the number of packs stays the same. Managers only; in the audit trail.
  Future<void> changeUnitsPerPack(String medicineId, int newUnitsPerPack);

  /// Fixes a received batch's expiry, received date, MRP or purchase price.
  /// Managers only; never changes the quantity; logged in the audit trail.
  Future<void> correctBatch(String batchId, BatchCorrection correction);

  Future<CustomerCredit> createCustomer({
    required String name,
    required String phone,
    int creditLimitPaise = 0,
  });

  Future<void> receiveCreditPayment({
    required String customerId,
    required int amountPaise,
    String notes = '',
  });

  Future<void> updateStore(StoreProfile profile);

  // ------------------------------------------------ photographed supplier bills

  Stream<List<BillScan>> watchBillScans({int limit = 60});

  /// Saves a photographed bill (any staff member may capture one). The
  /// [jpeg] picture is stored separately and must be under 900 KB.
  Future<BillScan> createBillScan({required BillDraft draft, required String ocrText, Uint8List? jpeg});

  /// Saves corrections to a draft. Managers, or the person who captured it.
  Future<void> updateBillScanDraft(String id, BillDraft draft);

  Future<Uint8List?> billScanImage(String id);

  /// Marks a bill received (managers, after its lines became stock) or
  /// discarded (never deleted — the picture stays on record).
  Future<void> setBillScanStatus(String id, BillScanStatus status, {int receivedLines = 0});

  // ----------------------------------------------- phone → counter scanning

  Stream<List<ScanStation>> watchStations();
  Future<void> saveStation(ScanStation station);
  Future<void> sendScan(ScanEvent event);
  /// Scans sent to a counter lately ([recentScans]); older ones are done with.
  Stream<List<ScanEvent>> watchScansFor(String stationId);
  /// Scans this user has sent lately, whatever their status — powers the
  /// "not delivered" list (scans no counter picked up in time).
  Stream<List<ScanEvent>> watchSentScans(String uid);
  Future<void> markScanDone(String eventId);
  /// Only the phone that sent it can call this — the 3-second undo window.
  Future<void> markScanCancelled(String eventId);
  String newId();

  void dispose() {}
}

/// How far back the phone ↔ counter scans are followed. A scan is used within
/// seconds; without a limit every scan ever sent would be read again each
/// time the app opens.
const recentScans = Duration(days: 2);

/// Lists that are followed live begin with a whole day: opened again on the
/// same day the app then asks the store for just the same as before, and
/// only what is new has to come.
DateTime startOfDay(DateTime t) => DateTime(t.year, t.month, t.day);

/// Part of a list read from the store, and whether it is surely all of it.
typedef HistoryPage<T> = ({List<T> items, bool fromServer});

void requireManager(Actor actor, String action) {
  if (!actor.role.canManageStock) {
    throw NotPermittedException('Only an owner or pharmacist can $action.');
  }
}
