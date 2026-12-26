import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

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
import '../domain/services/loose_return.dart';
import '../domain/services/batch_correction.dart';
import '../domain/services/stock_adjustment.dart';
import '../domain/services/billing_calculator.dart';
import '../domain/services/checkout_engine.dart';
import '../domain/services/sale_edit.dart';
import '../domain/services/saved_once.dart';
import '../domain/services/invoice_number.dart';
import '../domain/services/known_customer.dart';
import '../domain/services/master_corrections.dart';
import '../domain/services/stock_receipt.dart';
import 'direct_transactions.dart';
import 'live_parts.dart';
import 'pharmacy_repository.dart';

/// Cloud Firestore backend shared by every device of the store.
///
/// Layout (all under stores/{storeId}, see firestore.rules):
///   medicines/{id}, batches/{id}, sales/{id}, purchases/{id},
///   customers/{id}/ledger/{id}, counters/{financialYear}, auditLog/{id}
///
/// Every stock movement runs in a transaction that reads everything it needs
/// before writing anything (Rule 3), so two counters selling the last strip
/// at the same moment cannot both succeed.
class FirestorePharmacyRepository implements PharmacyRepository {
  FirestorePharmacyRepository(this._db, {required this.storeId, required this.actor, this.cuts, this.direct});

  final FirebaseFirestore _db;

  /// Another way to save, where the SDK's own holds the whole app up (Windows).
  final DirectTransactions? direct;

  /// Where this device remembers how the list of batches was cut last time.
  final PartsMemory? cuts;

  @override
  final String storeId;

  @override
  final Actor actor;

  @override
  bool get isShared => true;

  DocumentReference<Map<String, dynamic>> get _store => _db.collection('stores').doc(storeId);
  CollectionReference<Map<String, dynamic>> get _medicines => _store.collection('medicines');
  CollectionReference<Map<String, dynamic>> get _batches => _store.collection('batches');
  CollectionReference<Map<String, dynamic>> get _sales => _store.collection('sales');
  CollectionReference<Map<String, dynamic>> get _purchases => _store.collection('purchases');
  CollectionReference<Map<String, dynamic>> get _customers => _store.collection('customers');
  CollectionReference<Map<String, dynamic>> get _audit => _store.collection('auditLog');
  CollectionReference<Map<String, dynamic>> get _billScans => _store.collection('billScans');
  CollectionReference<Map<String, dynamic>> get _billImages => _store.collection('billScanImages');
  CollectionReference<Map<String, dynamic>> get _stations => _store.collection('stations');
  CollectionReference<Map<String, dynamic>> get _scanEvents => _store.collection('scanEvents');
  CollectionReference<Map<String, dynamic>> get _returns => _store.collection('saleReturns');
  CollectionReference<Map<String, dynamic>> get _distributors => _store.collection('distributors');
  CollectionReference<Map<String, dynamic>> get _supplierBills => _store.collection('supplierBills');
  CollectionReference<Map<String, dynamic>> get _supplierPayments => _store.collection('supplierPayments');

  /// Runs [body] as one transaction. When another device changed one of its
  /// records at the same moment, Firestore runs it again by itself; but the
  /// rules may look first (a bill number must be exactly the next one, what
  /// is on record can't be written over) and refuse it. So a refusal is
  /// believed only when it comes again on fresh records.
  Future<T> _transact<T>(Future<T> Function(Transaction tx) body, {int tries = 4}) async {
    for (var round = 1;; round++) {
      try {
        return await _runOnce(body, refused: round - 1, last: round >= tries);
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied' || round >= tries) rethrow;
        // Not all at once again.
        await Future<void>.delayed(Duration(milliseconds: 80 + Random().nextInt(240)));
      }
    }
  }

  /// The direct way where there is one, and the SDK's whenever that one
  /// doesn't work: a bill must never depend on the newer of the two. Whoever
  /// saves finds what is on record already, so nothing is saved twice.
  Future<T> _runOnce<T>(Future<T> Function(Transaction tx) body, {required int refused, required bool last}) async {
    final way = direct;
    if (way == null || !way.usable) return _throughSdk(body);
    // Refused to the last: the SDK is asked too, before that is believed.
    if (last) {
      final result = await _throughSdk(body);
      if (refused > 1) way.rest();
      return result;
    }
    try {
      return await way.run(body);
    } on NotThisWay {
      way.rest();
    } on FirebaseException catch (e) {
      if (!const {'unavailable', 'deadline-exceeded'}.contains(e.code) || !await _sdkReachesStore()) rethrow;
      way.rest();
    }
    return _throughSdk(body);
  }

  Future<T> _throughSdk<T>(Future<T> Function(Transaction tx) body) async {
    try {
      return await _db.runTransaction<T>(body);
    } on FirebaseException catch (e) {
      throw named(e);
    }
  }

  /// Out of a transaction the Windows SDK gives a sentence, or "unknown",
  /// where the code should be: this puts the code back, so that it can be
  /// understood and said in plain words.
  @visibleForTesting
  static FirebaseException named(FirebaseException e) {
    if (e.code != 'unknown' && RegExp(r'^[a-z]+(-[a-z]+)*$').hasMatch(e.code)) return e;
    final said = '${e.code} ${e.message}'.toLowerCase();
    for (final (words, code) in const [
      ('insufficient permissions', 'permission-denied'),
      ('permission_denied', 'permission-denied'),
      ('unavailable', 'unavailable'),
      ('failed to connect', 'unavailable'),
      ('client is offline', 'unavailable'),
      ('resource_exhausted', 'resource-exhausted'),
      ('quota exceeded', 'resource-exhausted'),
      ('deadline', 'deadline-exceeded'),
      ('timed out', 'deadline-exceeded'),
    ]) {
      if (said.contains(words)) return FirebaseException(plugin: e.plugin, code: code, message: e.message);
    }
    return e;
  }

  Future<bool> _sdkReachesStore() async {
    try {
      await _store.get(const GetOptions(source: Source.server)).timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Fetches in one trip what [tx] is going to read next, where that can be
  /// done. Only for speed: a save still asks for each record itself.
  static Future<void> _ahead(Transaction tx, Iterable<DocumentReference<Map<String, dynamic>>?> refs) async {
    if (tx is! DirectTransaction) return;
    try {
      await tx.ahead(refs.nonNulls);
    } on FirebaseException catch (e) {
      // One of them may not be read: it shows which when each is asked for.
      if (e.code != 'permission-denied') rethrow;
    }
  }

  /// Firestore documents are limited to 1 MiB; keep the picture well under.
  static const maxImageBytes = 900 * 1024;

  /// Firestore returns [Timestamp]s; domain models only know [DateTime].
  static Object? _normalise(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is Blob) return value.bytes;
    if (value is Map) return value.map((k, v) => MapEntry(k as String, _normalise(v)));
    if (value is List) return value.map(_normalise).toList();
    return value;
  }

  static Map<String, dynamic> _read(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = Map<String, dynamic>.from(_normalise(snapshot.data() ?? const {}) as Map);
    data['id'] = (data['id'] as String?)?.isNotEmpty == true ? data['id'] : snapshot.id;
    return data;
  }

  Map<String, dynamic> _auditEntry(String action, String refId, String details) => {
        'storeId': storeId,
        'action': action,
        'refId': refId,
        'details': details,
        'uid': actor.uid,
        'userName': actor.name,
        'timestamp': DateTime.now(),
      };

  @override
  Stream<StoreProfile> watchStore() => _store.snapshots().map((s) {
        final data = _read(s);
        data['storeId'] = storeId;
        return StoreProfile.fromMap(data);
      });

  @override
  Stream<List<Medicine>> watchMedicines() => _allMedicines
      .watch()
      .map((all) => [for (final (_, m) in all.toList()..sort((a, b) => a.$1.compareTo(b.$1))) m]);

  /// Each with the name to sort by. In one part: a sale doesn't change them.
  late final _allMedicines = LiveParts<(String, Medicine)>(
    parts: (_) => [_medicines],
    make: (d) {
      final m = Medicine.fromMap(_read(d));
      return (m.name.toLowerCase(), m);
    },
    tooUneven: (_) => false,
  );

  @override
  Stream<List<Batch>> watchBatches() => _allBatches.watch();

  /// Cut by medicine, about [_partOfBatches] in each: a sale changes a few
  /// batches, and only their parts come again.
  late final _allBatches = LiveParts<Batch>(
    parts: (known) async {
      final at = known.isEmpty ? await cuts?.load('batches-$storeId') ?? const [] : _cutsOf(known);
      return [
        for (var i = 0; i <= at.length; i++)
          () {
            StoreQuery part = _batches;
            if (i > 0) part = part.where('medicineId', isGreaterThanOrEqualTo: at[i - 1]);
            if (i < at.length) part = part.where('medicineId', isLessThan: at[i]);
            return part;
          }(),
      ];
    },
    make: (d) => Batch.fromMap(_read(d)),
    tooUneven: (lengths) => lengths.any((n) => n > 3 * _partOfBatches && n * lengths.length > 2 * lengths.fold(0, (a, b) => a + b)) ||
        (lengths.length == 1 && lengths.single > 2 * _partOfBatches),
    onParted: (all) => cuts?.save('batches-$storeId', _cutsOf(all)),
  );

  static const _partOfBatches = 150;

  /// The medicines at which a new part begins.
  static List<String> _cutsOf(List<Batch> all) {
    final ids = [for (final b in all) b.medicineId]..sort();
    final size = ids.length > 20 * _partOfBatches ? ids.length ~/ 20 : _partOfBatches;
    final at = <String>[];
    var from = 0;
    for (var i = 1; i < ids.length; i++) {
      if (i - from < size || ids[i] == ids[i - 1]) continue;
      at.add(ids[i]);
      from = i;
    }
    return at;
  }

  /// The latest [limit] of a list that grows at one end: today's in one
  /// part, all before that in another, which hardly ever changes. Opened
  /// again on the same day it asks for just the same, so that Firestore only
  /// has to send what is new. On a very busy day the first part begins with
  /// the hour.
  static LiveParts<T> _latest<T>(
    CollectionReference<Map<String, dynamic>> all,
    T Function(Map<String, dynamic> data) make, {
    required DateTime Function(T item) dateOf,
    String field = 'createdAt',
    int? limit,
    DateTime Function()? since,
  }) {
    const many = 100;
    late DateTime from;
    return LiveParts<T>(
      parts: (known) {
        final now = DateTime.now(), today = startOfDay(now);
        final busy = known.where((x) => !dateOf(x).isBefore(today)).length > many;
        from = busy ? today.add(Duration(hours: now.hour)) : today;
        var before = all.where(field, isLessThan: from);
        if (since != null) before = before.where(field, isGreaterThanOrEqualTo: since());
        before = before.orderBy(field, descending: true);
        return [
          all.where(field, isGreaterThanOrEqualTo: from).orderBy(field, descending: true),
          limit == null ? before : before.limit(limit),
        ];
      },
      make: (d) => make(_read(d)),
      tooUneven: (lengths) => lengths.first > many || DateTime.now().day != from.day,
      limit: limit,
    );
  }

  final _latestSales = <int, LiveParts<SaleInvoice>>{};

  @override
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300}) =>
      (_latestSales[limit] ??= _latest(_sales, SaleInvoice.fromMap, dateOf: (s) => s.createdAt, limit: limit)).watch();

  @override
  Future<List<SaleInvoice>> salesBetween(DateTime from, DateTime to) async => (await readSales(from, to)).items;

  @override
  Future<HistoryPage<SaleInvoice>> readSales(DateTime from, DateTime to) => _readAll(_sales, from, to, SaleInvoice.fromMap);

  /// How many records are read at a time: many thousands at once would hold
  /// the screen up while they are unpacked.
  static const _page = 300;

  /// Everything dated in [from, to), newest first, read page by page.
  Future<HistoryPage<T>> _readAll<T>(CollectionReference<Map<String, dynamic>> collection, DateTime from, DateTime to,
      T Function(Map<String, dynamic> data) make) async {
    final found = <String, T>{};
    var fromServer = true;
    DateTime? last;
    while (true) {
      final since = collection.where('createdAt', isGreaterThanOrEqualTo: from);
      // The next page begins with what is dated like the last one read, in
      // case there are more of the same moment.
      final part = last == null
          ? since.where('createdAt', isLessThan: to)
          : since.where('createdAt', isLessThanOrEqualTo: last);
      final q = await part.orderBy('createdAt', descending: true).limit(_page).get();
      if (q.metadata.isFromCache) fromServer = false;
      final before = found.length;
      for (final d in q.docs) {
        found.putIfAbsent(d.id, () => make(_read(d)));
      }
      if (q.docs.length < _page || found.length == before) break;
      last = (q.docs.last.data()['createdAt'] as Timestamp).toDate();
    }
    return (items: found.values.toList(), fromServer: fromServer);
  }

  @override
  Future<List<SaleInvoice>> salesOfMobile(String mobile) async {
    final spellings = KnownCustomer.spellings(mobile);
    if (spellings.isEmpty) return const [];
    // One field, so no index of its own; a read per bill of this customer.
    final q = await _sales.where('customerPhone', whereIn: spellings).get();
    return q.docs.map((d) => SaleInvoice.fromMap(_read(d))).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Stream<SaleInvoice?> watchSale(String saleId) =>
      _sales.doc(saleId).snapshots().map((d) => d.exists ? SaleInvoice.fromMap(_read(d)) : null);

  // One field each, so neither needs an index of its own.
  @override
  Stream<List<SaleInvoice>> watchSalesCancelledSince(DateTime since) => _salesSince('cancelledAt', since);

  @override
  Stream<List<SaleInvoice>> watchSalesEditedSince(DateTime since) => _salesSince('editedAt', since);

  Stream<List<SaleInvoice>> _salesSince(String field, DateTime since) => _sales
      .where(field, isGreaterThanOrEqualTo: since)
      .snapshots()
      .map((q) => q.docs.map((d) => SaleInvoice.fromMap(_read(d))).toList());

  @override
  Future<List<PurchaseRecord>> purchasesOf(String medicineId) async {
    final q = await _purchases.where('medicineId', isEqualTo: medicineId).get();
    return q.docs.map((d) => PurchaseRecord.fromMap(_read(d))).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<HistoryPage<PurchaseRecord>> readPurchases(DateTime from, DateTime to) =>
      _readAll(_purchases, from, to, PurchaseRecord.fromMap);

  @override
  Stream<List<PurchaseRecord>> watchRecentPurchases({int limit = 200}) =>
      (_latestPurchases[limit] ??= _latest(_purchases, PurchaseRecord.fromMap, dateOf: (p) => p.createdAt, limit: limit)).watch();
  final _latestPurchases = <int, LiveParts<PurchaseRecord>>{};

  @override
  Stream<List<CustomerCredit>> watchCustomers() => _customers.snapshots().map((q) =>
      q.docs.map((d) => CustomerCredit.fromMap(_read(d))).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));

  @override
  Stream<List<CreditLedgerEntry>> watchLedger(String customerId) => _customers
      .doc(customerId)
      .collection('ledger')
      .orderBy('timestamp', descending: true)
      .snapshots()
      .map((q) => q.docs.map((d) => CreditLedgerEntry.fromMap(_read(d))).toList());

  /// Where something is saved: under [id], so that a second try finds what
  /// the first one saved, or as a new record.
  static DocumentReference<Map<String, dynamic>> _recordIn(CollectionReference<Map<String, dynamic>> all, String? id) =>
      id == null || id.isEmpty ? all.doc() : all.doc(id);

  @override
  Future<SaleInvoice> checkout(CheckoutRequest request) {
    final firstRef = _recordIn(_sales, request.saleId);
    final spareRef = _sales.doc();
    return _transact<SaleInvoice>((tx) async {
      final now = DateTime.now();
      final counterRef = _store.collection('counters').doc(InvoiceNumber.financialYear(now));

      // ---- reads (all before any write) ----
      await _ahead(tx, [
        firstRef,
        counterRef,
        for (final l in request.lines) ...[_batches.doc(l.batchId), _medicines.doc(l.medicineId)],
        if (request.paymentMode == PaymentMode.credit && request.customerId != null) _customers.doc(request.customerId),
      ]);
      // On record already, and only the answer was lost: Firestore repeats a
      // transaction by itself when the internet drops, and so does the
      // counter. The medicines must not be sold a second time.
      final firstSnap = await tx.get(firstRef);
      final saved = SavedOnce.sale(firstSnap.exists ? SaleInvoice.fromMap(_read(firstSnap)) : null);
      if (saved != null) return saved;
      var saleRef = firstRef;
      if (firstSnap.exists) {
        // That one was cancelled since: this is a new sale, and also only one.
        final again = await tx.get(spareRef);
        if (again.exists) return SaleInvoice.fromMap(_read(again));
        saleRef = spareRef;
      }

      final counterSnap = await tx.get(counterRef);
      final batches = <String, Batch>{};
      for (final id in request.lines.map((l) => l.batchId).toSet()) {
        final snap = await tx.get(_batches.doc(id));
        if (snap.exists) batches[id] = Batch.fromMap(_read(snap));
      }
      final medicines = <String, Medicine>{};
      for (final id in batches.values.map((b) => b.medicineId).toSet()) {
        final snap = await tx.get(_medicines.doc(id));
        if (snap.exists) medicines[id] = Medicine.fromMap(_read(snap));
      }
      CustomerCredit? customer;
      if (request.paymentMode == PaymentMode.credit && request.customerId != null) {
        final snap = await tx.get(_customers.doc(request.customerId));
        if (!snap.exists) throw const CheckoutException(['That customer account no longer exists.']);
        customer = CustomerCredit.fromMap(_read(snap));
      }

      final plan = CheckoutEngine.plan(request: request, medicines: medicines, batches: batches, now: now);
      if (customer != null &&
          customer.creditLimitPaise > 0 &&
          customer.outstandingBalancePaise + plan.summary.payablePaise > customer.creditLimitPaise) {
        throw CheckoutException([
          '${customer.name} would exceed their credit limit of ${formatRupees(customer.creditLimitPaise)} '
              '(outstanding ${formatRupees(customer.outstandingBalancePaise)}).',
        ]);
      }

      final serial = counterSnap.exists ? (counterSnap.data()!['next'] as num).toInt() : 1;
      final sale = SaleInvoice(
        id: saleRef.id,
        storeId: storeId,
        invoiceNumber: InvoiceNumber.format(now, serial),
        createdAt: now,
        createdBy: actor.uid,
        createdByName: actor.name,
        customerName: customer?.name ??
            (request.customerName.trim().isEmpty ? SaleInvoice.walkIn : request.customerName.trim()),
        customerPhone: customer?.phoneNumber ?? request.customerPhone.trim(),
        customerId: customer?.id,
        paymentMode: request.paymentMode,
        lines: plan.lines,
        slabs: plan.summary.slabs,
        grossPaise: plan.summary.grossPaise,
        payablePaise: plan.summary.payablePaise,
        billDiscountPaise: request.billDiscountPaise,
        cashPaise: CheckoutEngine.splitOf(request, plan.summary.payablePaise).cash,
        upiPaise: CheckoutEngine.splitOf(request, plan.summary.payablePaise).upi,
        prescription: plan.lines.any((l) => l.scheduleType.requiresRegisterEntry) ? request.prescription : null,
      );

      // ---- writes ----
      for (final entry in plan.newBatchQuantities.entries) {
        tx.update(_batches.doc(entry.key), {'quantity': entry.value});
      }
      if (counterSnap.exists) {
        tx.update(counterRef, {'next': serial + 1});
      } else {
        tx.set(counterRef, {'storeId': storeId, 'next': serial + 1});
      }
      tx.set(saleRef, sale.toMap());
      if (customer != null) {
        final entryRef = _customers.doc(customer.id).collection('ledger').doc();
        tx.update(_customers.doc(customer.id), {
          'outstandingBalancePaise': customer.outstandingBalancePaise + sale.payablePaise,
        });
        tx.set(
          entryRef,
          CreditLedgerEntry(
            id: entryRef.id,
            storeId: storeId,
            customerId: customer.id,
            type: CreditEntryType.creditSale,
            amountPaise: sale.payablePaise,
            invoiceNumber: sale.invoiceNumber,
            timestamp: now,
            createdBy: actor.uid,
            createdByName: actor.name,
          ).toMap(),
        );
      }
      return sale;
    });
  }

  @override
  Future<void> cancelSale(String saleId, String reason) async {
    requireManager(actor, 'cancel a sale');
    final trimmed = reason.trim();
    if (trimmed.isEmpty) throw const OperationException(['Enter a reason for cancelling.']);
    await _transact<void>((tx) async {
      final saleSnap = await tx.get(_sales.doc(saleId));
      if (!saleSnap.exists) throw const OperationException(['Sale not found.']);
      final sale = SaleInvoice.fromMap(_read(saleSnap));
      if (sale.isCancelled) throw const OperationException(['This sale is already cancelled.']);
      if (sale.hasReturns) {
        throw const OperationException(['Items from this bill were returned. Return the rest instead of cancelling.']);
      }
      await _ahead(tx, _recordsOf(sale));

      final medicines = <String, Medicine>{};
      for (final id in sale.lines.map((l) => l.medicineId).toSet()) {
        final snap = await tx.get(_medicines.doc(id));
        if (snap.exists) medicines[id] = Medicine.fromMap(_read(snap));
      }
      final returned = <String, int>{};
      for (final line in sale.lines) {
        final units = medicines[line.medicineId]?.unitsNowFor(line.quantity, line.unitsPerPack) ?? line.quantity;
        returned.update(line.batchId, (v) => v + units, ifAbsent: () => units);
      }
      final batchQuantities = <String, int>{};
      for (final id in returned.keys) {
        final snap = await tx.get(_batches.doc(id));
        if (snap.exists) batchQuantities[id] = (snap.data()!['quantity'] as num).toInt();
      }
      CustomerCredit? customer;
      if (sale.customerId != null) {
        final snap = await tx.get(_customers.doc(sale.customerId));
        if (snap.exists) customer = CustomerCredit.fromMap(_read(snap));
      }

      final now = DateTime.now();
      tx.update(_sales.doc(saleId), {
        'status': SaleStatus.cancelled.name,
        'cancellationReason': trimmed,
        'cancelledAt': now,
        'cancelledBy': actor.uid,
        'cancelledByName': actor.name,
      });
      for (final entry in batchQuantities.entries) {
        tx.update(_batches.doc(entry.key), {'quantity': entry.value + returned[entry.key]!});
      }
      if (customer != null) {
        final entryRef = _customers.doc(customer.id).collection('ledger').doc();
        tx.update(_customers.doc(customer.id), {
          'outstandingBalancePaise': customer.outstandingBalancePaise - sale.payablePaise,
        });
        tx.set(
          entryRef,
          CreditLedgerEntry(
            id: entryRef.id,
            storeId: storeId,
            customerId: customer.id,
            type: CreditEntryType.saleCancelled,
            amountPaise: sale.payablePaise,
            invoiceNumber: sale.invoiceNumber,
            notes: trimmed,
            timestamp: now,
            createdBy: actor.uid,
            createdByName: actor.name,
          ).toMap(),
        );
      }
      tx.set(_audit.doc(), _auditEntry('sale_cancelled', saleId, '${sale.invoiceNumber}: $trimmed'));
    });
  }

  @override
  Future<SaleInvoice> editSale(String saleId, CheckoutRequest request) async {
    requireManager(actor, 'edit a bill');
    final newRef = _recordIn(_sales, request.saleId);
    return _transact<SaleInvoice>((tx) async {
      final now = DateTime.now();
      // ---- reads (all before any write) ----
      await _ahead(tx, [
        newRef,
        _sales.doc(saleId),
        for (final l in request.lines) ...[_batches.doc(l.batchId), _medicines.doc(l.medicineId)],
      ]);
      final saved = await tx.get(newRef); // corrected already: see checkout
      if (saved.exists) return SaleInvoice.fromMap(_read(saved));
      final oldSnap = await tx.get(_sales.doc(saleId));
      if (!oldSnap.exists) throw const OperationException(['Bill not found.']);
      final old = SaleInvoice.fromMap(_read(oldSnap));
      final refusal = SaleEdit.refusal(old);
      if (refusal != null) throw OperationException([refusal]);
      await _ahead(tx, [
        ..._recordsOf(old),
        if (request.paymentMode == PaymentMode.credit && request.customerId != null) _customers.doc(request.customerId),
      ]);

      final batchIds = {...old.lines.map((l) => l.batchId), ...request.lines.map((l) => l.batchId)};
      final batches = <String, Batch>{};
      for (final id in batchIds) {
        final snap = await tx.get(_batches.doc(id));
        if (snap.exists) batches[id] = Batch.fromMap(_read(snap));
      }
      final medicines = <String, Medicine>{};
      for (final id in {...old.lines.map((l) => l.medicineId), ...batches.values.map((b) => b.medicineId)}) {
        final snap = await tx.get(_medicines.doc(id));
        if (snap.exists) medicines[id] = Medicine.fromMap(_read(snap));
      }
      final customers = <String, CustomerCredit>{};
      final newCustomerId = request.paymentMode == PaymentMode.credit ? request.customerId : null;
      for (final id in {old.customerId, newCustomerId}.whereType<String>()) {
        final snap = await tx.get(_customers.doc(id));
        if (snap.exists) customers[id] = CustomerCredit.fromMap(_read(snap));
      }
      if (newCustomerId != null && !customers.containsKey(newCustomerId)) {
        throw const CheckoutException(['That customer account no longer exists.']);
      }

      // The old bill's stock goes back first; the corrected bill is checked
      // against that. Expiry is judged on the bill's own date.
      final back = SaleEdit.stockBack(old, medicines);
      final restored = {
        for (final b in batches.values) b.id: b.copyWith(quantity: b.quantity + (back[b.id] ?? 0)),
      };
      final plan = CheckoutEngine.plan(request: request, medicines: medicines, batches: restored, now: old.createdAt);

      // Udhaar: the old amount comes off the old account, the new amount goes
      // on the new one (the same account, usually).
      final balances = {for (final c in customers.values) c.id: c.outstandingBalancePaise};
      if (old.customerId != null && balances.containsKey(old.customerId)) {
        balances[old.customerId!] = balances[old.customerId!]! - old.payablePaise;
      }
      final newCustomer = newCustomerId == null ? null : customers[newCustomerId];
      if (newCustomer != null) {
        final after = balances[newCustomer.id]! + plan.summary.payablePaise;
        if (newCustomer.creditLimitPaise > 0 && after > newCustomer.creditLimitPaise) {
          throw CheckoutException([
            '${newCustomer.name} would exceed their credit limit of ${formatRupees(newCustomer.creditLimitPaise)}.',
          ]);
        }
        balances[newCustomer.id] = after;
      }

      final sale = SaleEdit.corrected(
        id: newRef.id,
        old: old,
        request: request,
        plan: plan,
        actorUid: actor.uid,
        actorName: actor.name,
        now: now,
        customerName: newCustomer?.name ??
            (request.customerName.trim().isEmpty ? SaleInvoice.walkIn : request.customerName.trim()),
        customerPhone: newCustomer?.phoneNumber ?? request.customerPhone.trim(),
        customerId: newCustomer?.id,
      );

      // ---- writes ----
      tx.update(_sales.doc(saleId), {
        'status': SaleStatus.cancelled.name,
        'cancellationReason': SaleInvoice.editedReason,
        'cancelledAt': now,
        'cancelledBy': actor.uid,
        'cancelledByName': actor.name,
      });
      for (final b in restored.values) {
        final quantity = plan.newBatchQuantities[b.id] ?? b.quantity;
        if (quantity != batches[b.id]!.quantity) tx.update(_batches.doc(b.id), {'quantity': quantity});
      }
      tx.set(newRef, sale.toMap());
      for (final c in customers.values) {
        if (balances[c.id] != c.outstandingBalancePaise) {
          tx.update(_customers.doc(c.id), {'outstandingBalancePaise': balances[c.id]});
        }
      }
      void ledger(String customerId, CreditEntryType type, int amount) {
        final entryRef = _customers.doc(customerId).collection('ledger').doc();
        tx.set(
          entryRef,
          CreditLedgerEntry(
            id: entryRef.id,
            storeId: storeId,
            customerId: customerId,
            type: type,
            amountPaise: amount,
            invoiceNumber: old.invoiceNumber,
            notes: 'Bill edited',
            timestamp: now,
            createdBy: actor.uid,
            createdByName: actor.name,
          ).toMap(),
        );
      }

      if (old.customerId != null && customers.containsKey(old.customerId)) {
        ledger(old.customerId!, CreditEntryType.saleCancelled, old.payablePaise);
      }
      if (newCustomer != null) ledger(newCustomer.id, CreditEntryType.creditSale, sale.payablePaise);
      tx.set(
        _audit.doc(),
        _auditEntry('sale_edited', sale.id,
            '${old.invoiceNumber}: ${formatRupees(old.payablePaise)} → ${formatRupees(sale.payablePaise)}'),
      );
      return sale;
    });
  }

  @override
  Future<bool> receiveStock(StockReceipt receipt) async {
    requireManager(actor, 'receive stock');
    final purchaseRef = _recordIn(_purchases, receipt.id);
    try {
      await _receiveStock(receipt, purchaseRef, withAccounts: true);
      return true;
    } on FirebaseException catch (e) {
      // Until the owner publishes the rules for Purchase & Payment, the
      // supplier-bill part is refused; the stock itself must still go in.
      if (e.code != 'permission-denied' || receipt.distributorId.isEmpty) rethrow;
      await _receiveStock(receipt, purchaseRef, withAccounts: false);
      return false;
    }
  }

  Future<void> _receiveStock(StockReceipt receipt, DocumentReference<Map<String, dynamic>> purchaseRef,
      {required bool withAccounts}) async {
    final medicine = receipt.medicine.copyWith(storeId: storeId);
    final batchRef = _batches.doc(receipt.batchId);
    final medicineRef = _medicines.doc(medicine.id);

    // Without the rules for the accounts every line is refused at first:
    // asked twice is enough to know.
    await _transact<void>(tries: withAccounts ? 2 : 4, (tx) async {
      final now = DateTime.now();
      final hasSupplier = withAccounts && receipt.distributorId.isNotEmpty;
      final billRef = hasSupplier ? _supplierBills.doc(receipt.supplierBillId(now)) : null;
      final distRef = hasSupplier ? _distributors.doc(receipt.distributorId) : null;
      await _ahead(tx, [purchaseRef, medicineRef, batchRef, billRef, distRef]);
      final saved = await tx.get(purchaseRef); // in stock already: see checkout
      if (saved.exists) {
        final problem = SavedOnce.receiptProblem(PurchaseRecord.fromMap(_read(saved)), receipt);
        if (problem != null) throw AlreadySavedException(problem);
        return;
      }
      final medicineSnap = await tx.get(medicineRef);
      final batchSnap = await tx.get(batchRef);
      final existing = batchSnap.exists ? Batch.fromMap(_read(batchSnap)) : null;
      final billSnap = billRef == null ? null : await tx.get(billRef);
      final distSnap = distRef == null ? null : await tx.get(distRef);

      final problems = receipt.validate(now: now, existing: existing);
      if (problems.isNotEmpty) throw OperationException(problems);

      if (!medicineSnap.exists) {
        tx.set(medicineRef, medicine.copyWith(updatedAt: now).toMap());
      }
      if (existing != null) {
        tx.update(batchRef, {
          'quantity': existing.quantity + receipt.totalUnits,
          'purchasePricePaise': receipt.purchasePricePaise,
        });
      } else {
        tx.set(
          batchRef,
          Batch(
            id: receipt.batchId,
            storeId: storeId,
            medicineId: medicine.id,
            batchNumber: receipt.normalisedBatchNumber,
            expiryDate: receipt.expiryDate,
            purchasePricePaise: receipt.purchasePricePaise,
            mrpPaise: receipt.mrpPaise,
            quantity: receipt.totalUnits,
            createdAt: now,
          ).toMap(),
        );
      }
      tx.set(
        purchaseRef,
        PurchaseRecord(
          id: purchaseRef.id,
          storeId: storeId,
          medicineId: medicine.id,
          medicineName: medicine.name,
          batchId: receipt.batchId,
          batchNumber: receipt.normalisedBatchNumber,
          expiryDate: receipt.expiryDate,
          unitsPerPack: medicine.unitsPerPack,
          quantity: receipt.totalUnits,
          freeQuantity: receipt.freeUnits,
          purchasePricePaise: receipt.purchasePricePaise,
          mrpPaise: receipt.mrpPaise,
          supplierName: receipt.distributorName,
          supplierInvoiceNumber: receipt.supplierInvoiceNumber.trim(),
          billScanId: receipt.billScanId,
          createdAt: now,
          createdBy: actor.uid,
          createdByName: actor.name,
        ).toMap(),
      );
      if (billRef != null && distRef != null) {
        final before = billSnap!.exists ? SupplierBill.fromMap(_read(billSnap)) : null;
        final bill = receipt.billAfter(before, storeId: storeId, uid: actor.uid, userName: actor.name, now: now)!;
        if (before == null) {
          tx.set(billRef, bill.toMap());
        } else {
          tx.update(billRef, {
            'itemsPaise': bill.itemsPaise,
            'amountPaise': bill.amountPaise,
            'payment': bill.payment.name,
            'cancelled': false,
          });
        }
        if (!distSnap!.exists) {
          tx.set(distRef, Distributor(id: distRef.id, storeId: storeId, name: receipt.distributorName, createdAt: now).toMap());
        }
      }
    });
  }

  /// What a change of [sale] looks at: its medicines, batches and customer.
  Iterable<DocumentReference<Map<String, dynamic>>> _recordsOf(SaleInvoice sale) => [
        for (final l in sale.lines) ...[_batches.doc(l.batchId), _medicines.doc(l.medicineId)],
        if (sale.customerId != null) _customers.doc(sale.customerId),
      ];

  /// The return that is on record under [ref] already (see [checkout]).
  Future<SaleReturn?> _savedReturn(Transaction tx, DocumentReference<Map<String, dynamic>> ref,
      String? Function(SaleReturn before) problemOf) async {
    final snap = await tx.get(ref);
    if (!snap.exists) return null;
    final before = SaleReturn.fromMap(_read(snap));
    final problem = problemOf(before);
    if (problem != null) throw AlreadySavedException(problem);
    return before;
  }

  @override
  Future<SaleReturn> returnSaleItems({
    required String saleId,
    required Map<int, int> units,
    required RefundMode refundMode,
    String reason = '',
    String? id,
  }) async {
    requireManager(actor, 'take back a return');
    final returnRef = _recordIn(_returns, id);
    return _transact<SaleReturn>((tx) async {
      await _ahead(tx, [returnRef, _sales.doc(saleId)]);
      final saved = await _savedReturn(tx, returnRef, (before) => SavedOnce.returnProblem(before, units, refundMode));
      if (saved != null) return saved;
      final saleSnap = await tx.get(_sales.doc(saleId));
      if (!saleSnap.exists) throw const OperationException(['Bill not found.']);
      final sale = SaleInvoice.fromMap(_read(saleSnap));
      final ReturnPlan plan;
      try {
        plan = SaleReturnPlanner.plan(sale: sale, units: units, mode: refundMode);
      } on ReturnException catch (e) {
        throw OperationException(e.problems);
      }
      await _ahead(tx, [
        for (final l in plan.lines) ...[_batches.doc(l.batchId), _medicines.doc(l.medicineId)],
        if (refundMode == RefundMode.udhaar && sale.customerId != null) _customers.doc(sale.customerId),
      ]);
      final medicines = <String, Medicine>{};
      for (final id in plan.lines.map((l) => l.medicineId).toSet()) {
        final snap = await tx.get(_medicines.doc(id));
        if (snap.exists) medicines[id] = Medicine.fromMap(_read(snap));
      }
      final back = <String, int>{};
      for (final l in plan.lines) {
        final units = medicines[l.medicineId]?.unitsNowFor(l.quantity, l.unitsPerPack) ?? l.quantity;
        back.update(l.batchId, (v) => v + units, ifAbsent: () => units);
      }
      final quantities = <String, int>{};
      for (final id in back.keys) {
        final snap = await tx.get(_batches.doc(id));
        if (snap.exists) quantities[id] = (snap.data()!['quantity'] as num).toInt();
      }
      CustomerCredit? customer;
      if (refundMode == RefundMode.udhaar) {
        final snap = sale.customerId == null ? null : await tx.get(_customers.doc(sale.customerId));
        if (snap == null || !snap.exists) throw const OperationException(['The udhaar account no longer exists.']);
        customer = CustomerCredit.fromMap(_read(snap));
        if (plan.refundPaise > customer.outstandingBalancePaise) {
          throw OperationException(['Only ${formatRupees(customer.outstandingBalancePaise)} udhaar is left; '
              'give the rest back in cash.']);
        }
      }

      final now = DateTime.now();
      final ret = SaleReturn(
        id: returnRef.id,
        storeId: storeId,
        saleId: sale.id,
        invoiceNumber: sale.invoiceNumber,
        customerName: sale.customerName,
        lines: plan.lines,
        refundMode: refundMode,
        reason: reason.trim(),
        createdAt: now,
        createdBy: actor.uid,
        createdByName: actor.name,
      );
      for (final entry in quantities.entries) {
        tx.update(_batches.doc(entry.key), {'quantity': entry.value + back[entry.key]!});
      }
      tx.update(_sales.doc(sale.id), {
        'returnedUnits': plan.newReturnedUnits,
        'refundedPaise': sale.refundedPaise + plan.refundPaise,
      });
      tx.set(returnRef, ret.toMap());
      if (customer != null) {
        final entryRef = _customers.doc(customer.id).collection('ledger').doc();
        tx.update(_customers.doc(customer.id), {
          'outstandingBalancePaise': customer.outstandingBalancePaise - plan.refundPaise,
        });
        tx.set(
          entryRef,
          CreditLedgerEntry(
            id: entryRef.id,
            storeId: storeId,
            customerId: customer.id,
            type: CreditEntryType.saleCancelled,
            amountPaise: plan.refundPaise,
            invoiceNumber: sale.invoiceNumber,
            notes: 'Return${reason.trim().isEmpty ? '' : ': ${reason.trim()}'}',
            timestamp: now,
            createdBy: actor.uid,
            createdByName: actor.name,
          ).toMap(),
        );
      }
      tx.set(_audit.doc(), _auditEntry('sale_return', sale.id,
          '${sale.invoiceNumber}: ${formatRupees(plan.refundPaise)} back (${refundMode.label})'
              '${reason.trim().isEmpty ? '' : ' — ${reason.trim()}'}'));
      return ret;
    });
  }

  @override
  Future<SaleReturn> returnMedicines({
    required List<ReturnLine> lines,
    required RefundMode refundMode,
    String saleId = '',
    String invoiceNumber = '',
    String customerName = '',
    String reason = '',
    String? id,
  }) async {
    requireManager(actor, 'take back a return');
    final early = LooseReturn.problems(lines, refundMode);
    if (early.isNotEmpty) throw OperationException(early);
    final returnRef = _recordIn(_returns, id);
    return _transact<SaleReturn>((tx) async {
      // All reads first (a Firestore transaction rule), then the writes.
      await _ahead(tx, [
        returnRef,
        for (final l in lines) _batches.doc(l.batchId),
        if (saleId.isNotEmpty) _sales.doc(saleId),
      ]);
      final saved = await _savedReturn(tx, returnRef, (before) => SavedOnce.looseReturnProblem(before, lines, refundMode));
      if (saved != null) return saved;
      final back = <String, int>{};
      for (final l in lines) {
        back.update(l.batchId, (v) => v + l.quantity, ifAbsent: () => l.quantity);
      }
      final quantities = <String, int>{};
      final problems = <String>[];
      for (final id in back.keys) {
        final snap = await tx.get(_batches.doc(id));
        final medicineId = lines.firstWhere((l) => l.batchId == id).medicineId;
        if (!snap.exists || snap.data()!['medicineId'] != medicineId) {
          problems.add('${lines.firstWhere((l) => l.batchId == id).name}: that batch is not in stock records.');
          continue;
        }
        quantities[id] = (snap.data()!['quantity'] as num).toInt();
      }
      SaleInvoice? sale;
      if (saleId.isNotEmpty) {
        final snap = await tx.get(_sales.doc(saleId));
        if (snap.exists) sale = SaleInvoice.fromMap(_read(snap));
        if (sale == null || sale.isCancelled) problems.add('Bill not found.');
      }
      if (problems.isNotEmpty) throw OperationException(problems);

      final ret = SaleReturn(
        id: returnRef.id,
        storeId: storeId,
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        customerName: customerName.trim().isEmpty ? SaleInvoice.walkIn : customerName.trim(),
        lines: lines,
        refundMode: refundMode,
        reason: reason.trim(),
        createdAt: DateTime.now(),
        createdBy: actor.uid,
        createdByName: actor.name,
      );
      for (final entry in quantities.entries) {
        tx.update(_batches.doc(entry.key), {'quantity': entry.value + back[entry.key]!});
      }
      if (sale != null) {
        tx.update(_sales.doc(sale.id), {
          'returnedUnits': sale.returnedUnits,
          'refundedPaise': sale.refundedPaise + ret.refundPaise,
        });
      }
      tx.set(returnRef, ret.toMap());
      tx.set(_audit.doc(), _auditEntry('medicine_return', sale?.id ?? returnRef.id,
          '${invoiceNumber.isEmpty ? 'Without bill' : invoiceNumber}: '
              '${lines.map((l) => l.name).join(', ')} — ${formatRupees(ret.refundPaise)} back (${refundMode.label})'
              '${reason.trim().isEmpty ? '' : ' — ${reason.trim()}'}'));
      return ret;
    });
  }

  @override
  Future<List<SaleReturn>> returnsBetween(DateTime from, DateTime to) async => (await readReturns(from, to)).items;

  @override
  Future<HistoryPage<SaleReturn>> readReturns(DateTime from, DateTime to) =>
      _readAll(_returns, from, to, SaleReturn.fromMap);

  @override
  Stream<List<SaleReturn>> watchReturnsSince(DateTime since) => _returns
      .where('createdAt', isGreaterThanOrEqualTo: since)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((q) => q.docs.map((d) => SaleReturn.fromMap(_read(d))).toList());

  @override
  Stream<List<SaleReturn>> watchReturnsFor(String saleId) => _returns
      .where('saleId', isEqualTo: saleId)
      .snapshots()
      .map((q) => q.docs.map((d) => SaleReturn.fromMap(_read(d))).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  @override
  Future<void> adjustBatchStock(String batchId, StockAdjustment adjustment) async {
    requireManager(actor, 'change stock');
    final problems = adjustment.problems();
    if (problems.isNotEmpty) throw OperationException(problems);
    final ref = _batches.doc(batchId);
    await _transact<void>((tx) async {
      final snap = await tx.get(ref); // read first (Rule 3)
      if (!snap.exists) throw const OperationException(['Batch not found.']);
      final batch = Batch.fromMap(_read(snap));
      if (batch.quantity == adjustment.newQuantity) return;
      tx.update(ref, {'quantity': adjustment.newQuantity});
      tx.set(_audit.doc(), _auditEntry('stock_adjusted', batchId, '${batch.batchNumber}: ${adjustment.describe(batch.quantity)}'));
    });
  }

  // ---------------------------------------- distributors, purchase & payment

  @override
  Stream<List<Distributor>> watchDistributors() => _distributors.snapshots().map((q) =>
      q.docs.map((d) => Distributor.fromMap(_read(d))).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));

  @override
  Stream<List<SupplierBill>> watchSupplierBills() => _supplierBills.snapshots().map((q) =>
      q.docs.map((d) => SupplierBill.fromMap(_read(d))).toList()..sort((a, b) => b.billDate.compareTo(a.billDate)));

  @override
  Stream<List<SupplierPayment>> watchSupplierPayments() => _supplierPayments.snapshots().map((q) =>
      q.docs.map((d) => SupplierPayment.fromMap(_read(d))).toList()..sort((a, b) => b.paidOn.compareTo(a.paidOn)));

  @override
  Future<void> saveDistributor(Distributor distributor) async {
    requireManager(actor, 'edit distributors');
    final problems = distributorProblems(distributor);
    if (problems.isNotEmpty) throw OperationException(problems);
    final ref = _distributors.doc(distributor.id);
    final before = await ref.get();
    var batch = _db.batch()
      ..set(ref, distributor.copyWith().toMap()..['storeId'] = storeId)
      ..set(_audit.doc(), _auditEntry('distributor_saved', distributor.id, distributor.name));
    var writes = 2;
    final oldName = before.exists ? readName(before.data()) : null;
    if (oldName != null && oldName != distributor.name) {
      // Bills and payments show the name; keep them in step.
      final bills = await _supplierBills.where('distributorId', isEqualTo: distributor.id).get();
      final pays = await _supplierPayments.where('distributorId', isEqualTo: distributor.id).get();
      for (final d in [...bills.docs, ...pays.docs]) {
        // One batch takes at most 500 writes; a distributor used for years
        // has more bills than that.
        if (writes == 450) {
          await batch.commit();
          batch = _db.batch();
          writes = 0;
        }
        batch.update(d.reference, {'distributorName': distributor.name});
        writes++;
      }
    }
    await batch.commit();
  }

  static String? readName(Map<String, dynamic>? data) => data?['name'] as String?;

  @override
  Future<void> saveSupplierBill(SupplierBill bill) async {
    requireManager(actor, 'record supplier bills');
    final problems = supplierBillProblems(bill);
    if (problems.isNotEmpty) throw OperationException(problems);
    final distRef = _distributors.doc(bill.distributorId);
    await _transact<void>((tx) async {
      final ref = _supplierBills.doc(bill.id);
      await _ahead(tx, [ref, distRef]);
      final snap = await tx.get(ref);
      final distSnap = await tx.get(distRef);
      final data = bill.toMap()..['storeId'] = storeId;
      if (snap.exists) {
        final before = SupplierBill.fromMap(_read(snap));
        data
          ..remove('createdAt')
          ..remove('createdBy')
          ..remove('createdByName')
          // Stock received meanwhile on another device keeps counting.
          ..['itemsPaise'] = before.itemsPaise;
        tx.update(ref, data);
        tx.set(_audit.doc(), _auditEntry('supplier_bill_edited', bill.id,
            '${bill.distributorName} ${bill.billNumber}: ${formatRupees(before.totalPaise)} → ${formatRupees(bill.totalPaise)}'
                '${before.payment != bill.payment ? ', ${before.payment.label} → ${bill.payment.label}' : ''}'
                '${bill.cancelled && !before.cancelled ? ', removed' : ''}'));
      } else {
        tx.set(ref, data
          ..['createdBy'] = actor.uid
          ..['createdByName'] = actor.name);
        tx.set(_audit.doc(), _auditEntry('supplier_bill_added', bill.id,
            '${bill.distributorName} ${bill.billNumber}: ${formatRupees(bill.totalPaise)} ${bill.payment.label}'));
      }
      if (!distSnap.exists) {
        tx.set(distRef, Distributor(id: bill.distributorId, storeId: storeId, name: bill.distributorName, createdAt: DateTime.now()).toMap());
      }
    });
  }

  @override
  Future<void> saveSupplierPayment(SupplierPayment payment) async {
    requireManager(actor, 'record payments');
    final problems = supplierPaymentProblems(payment);
    if (problems.isNotEmpty) throw OperationException(problems);
    final distRef = _distributors.doc(payment.distributorId);
    await _transact<void>((tx) async {
      final ref = _supplierPayments.doc(payment.id);
      await _ahead(tx, [ref, distRef]);
      final snap = await tx.get(ref);
      final distSnap = await tx.get(distRef);
      final data = payment.toMap()..['storeId'] = storeId;
      if (snap.exists) {
        final before = SupplierPayment.fromMap(_read(snap));
        data
          ..remove('createdAt')
          ..remove('createdBy')
          ..remove('createdByName');
        tx.update(ref, data);
        tx.set(_audit.doc(), _auditEntry('supplier_payment_edited', payment.id,
            '${payment.distributorName}: ${formatRupees(before.amountPaise)} → ${formatRupees(payment.amountPaise)}'
                '${payment.cancelled && !before.cancelled ? ', removed' : ''}'));
      } else {
        tx.set(ref, data
          ..['createdBy'] = actor.uid
          ..['createdByName'] = actor.name);
        tx.set(_audit.doc(), _auditEntry('supplier_payment_added', payment.id,
            '${payment.distributorName}: ${formatRupees(payment.amountPaise)} ${payment.via.label}'
                '${payment.billNumber.isEmpty ? '' : ' (bill ${payment.billNumber})'}'));
      }
      if (!distSnap.exists) {
        tx.set(distRef, Distributor(id: payment.distributorId, storeId: storeId, name: payment.distributorName, createdAt: DateTime.now()).toMap());
      }
    });
  }

  @override
  Future<void> saveMedicine(Medicine medicine, {Medicine? was}) async {
    requireManager(actor, 'edit the medicine master');
    Map<String, dynamic> entry(Medicine m) => _auditEntry('medicine_saved', m.id,
        '${m.name}: ${m.scheduleType.label}, GST ${m.gstRate}%, HSN ${m.hsnCode}');
    if (was != null) {
      final ref = _medicines.doc(medicine.id);
      await _transact<void>((tx) async {
        final snap = await tx.get(ref); // read first (Rule 3)
        final record = (snap.exists ? medicine.over(was, Medicine.fromMap(_read(snap))) : medicine)
            .copyWith(storeId: storeId, updatedAt: DateTime.now());
        tx
          ..set(ref, record.toMap())
          ..set(_audit.doc(), entry(record));
      });
      return;
    }
    final record = medicine.copyWith(storeId: storeId, updatedAt: DateTime.now());
    final batch = _db.batch()
      ..set(_medicines.doc(record.id), record.toMap())
      ..set(_audit.doc(), entry(record));
    await batch.commit();
  }

  @override
  String newMedicineId() => _medicines.doc().id;

  @override
  Future<void> setBatchBlocked(String batchId, bool blocked) async {
    requireManager(actor, 'block or unblock a batch');
    final batch = _db.batch()
      ..update(_batches.doc(batchId), {'isBlocked': blocked})
      ..set(_audit.doc(), _auditEntry(blocked ? 'batch_blocked' : 'batch_unblocked', batchId, batchId));
    await batch.commit();
  }

  @override
  Future<void> changeUnitsPerPack(String medicineId, int newUnitsPerPack) async {
    requireManager(actor, 'change a pack size');
    if (newUnitsPerPack < 1) throw const OperationException(['Units per pack must be at least 1.']);
    // Transactions can't query, so find the batch ids first, then read each
    // inside the transaction before writing (Rule 3).
    final ids = (await _batches.where('medicineId', isEqualTo: medicineId).get()).docs.map((d) => d.id).toList();
    await _transact<void>((tx) async {
      await _ahead(tx, [_medicines.doc(medicineId), ...ids.map(_batches.doc)]);
      final medSnap = await tx.get(_medicines.doc(medicineId));
      if (!medSnap.exists) throw const OperationException(['Medicine not found.']);
      final medicine = Medicine.fromMap(_read(medSnap));
      final batches = <Batch>[];
      for (final id in ids) {
        final snap = await tx.get(_batches.doc(id));
        if (snap.exists) batches.add(Batch.fromMap(_read(snap)));
      }
      final from = medicine.unitsPerPack;
      if (from == newUnitsPerPack) return;
      tx.update(_medicines.doc(medicineId), {
        'unitsPerPack': newUnitsPerPack,
        'previousUnitsPerPack': from,
        'minStock': convertPackUnits(medicine.minStock, from, newUnitsPerPack),
        'updatedAt': DateTime.now(),
      });
      final changes = <String>[];
      for (final b in batches) {
        final q = convertPackUnits(b.quantity, from, newUnitsPerPack);
        if (q != b.quantity) {
          tx.update(_batches.doc(b.id), {'quantity': q});
          changes.add('${b.batchNumber} ${b.quantity}→$q');
        }
      }
      tx.set(_audit.doc(), _auditEntry('pack_size_changed', medicineId,
          '${medicine.name}: $from → $newUnitsPerPack per pack${changes.isEmpty ? '' : ' (${changes.join(', ')})'}'));
    });
  }

  @override
  Future<void> correctBatch(String batchId, BatchCorrection correction) async {
    requireManager(actor, 'correct a batch');
    final problems = correction.problems(DateTime.now());
    if (problems.isNotEmpty) throw OperationException(problems);
    final ref = _batches.doc(batchId);
    await _transact<void>((tx) async {
      final snap = await tx.get(ref); // read first (Rule 3)
      if (!snap.exists) throw const OperationException(['Batch not found.']);
      final batch = Batch.fromMap(_read(snap));
      if (!correction.changes(batch)) return;
      // Only these four fields: the quantity belongs to receiving, selling
      // and cancelling, and may have changed since this screen opened.
      tx.update(ref, {
        'expiryDate': correction.expiryDate,
        'createdAt': correction.receivedAt,
        'mrpPaise': correction.mrpPaise,
        'purchasePricePaise': correction.purchasePricePaise,
      });
      tx.set(_audit.doc(), _auditEntry('batch_corrected', batchId, '${batch.batchNumber}: ${correction.describeAgainst(batch)}'));
    });
  }

  @override
  Future<CustomerCredit> createCustomer({
    required String name,
    required String phone,
    int creditLimitPaise = 0,
  }) async {
    if (name.trim().isEmpty) throw const OperationException(['Enter the customer\'s name.']);
    final ref = _customers.doc();
    final customer = CustomerCredit(
      id: ref.id,
      storeId: storeId,
      name: name.trim(),
      phoneNumber: phone.trim(),
      creditLimitPaise: creditLimitPaise,
      outstandingBalancePaise: 0,
      createdAt: DateTime.now(),
    );
    await ref.set(customer.toMap());
    return customer;
  }

  @override
  Future<void> receiveCreditPayment({
    required String customerId,
    required int amountPaise,
    String notes = '',
  }) async {
    if (amountPaise <= 0) throw const OperationException(['Enter the amount received.']);
    final customerRef = _customers.doc(customerId);
    final entryRef = customerRef.collection('ledger').doc();
    await _transact<void>((tx) async {
      await _ahead(tx, [entryRef, customerRef]);
      if ((await tx.get(entryRef)).exists) return; // repeated by itself: see checkout
      final snap = await tx.get(customerRef);
      if (!snap.exists) throw const OperationException(['Customer not found.']);
      final customer = CustomerCredit.fromMap(_read(snap));
      if (amountPaise > customer.outstandingBalancePaise) {
        throw OperationException([
          'Amount is more than the outstanding ${formatRupees(customer.outstandingBalancePaise)}.',
        ]);
      }
      final now = DateTime.now();
      tx.update(customerRef, {'outstandingBalancePaise': customer.outstandingBalancePaise - amountPaise});
      tx.set(
        entryRef,
        CreditLedgerEntry(
          id: entryRef.id,
          storeId: storeId,
          customerId: customerId,
          type: CreditEntryType.paymentReceived,
          amountPaise: amountPaise,
          notes: notes.trim(),
          timestamp: now,
          createdBy: actor.uid,
          createdByName: actor.name,
        ).toMap(),
      );
    });
  }

  @override
  Future<void> updateStore(StoreProfile profile) async {
    if (!actor.role.canEditStore) throw const NotPermittedException('Only the owner can edit store details.');
    final data = profile.toMap()..remove('storeId');
    for (final key in ['logoImage', 'signatureImage', 'sealImage']) {
      final v = data[key];
      if (v is Uint8List) data[key] = Blob(v);
    }
    final batch = _db.batch()
      ..update(_store, data)
      ..set(_audit.doc(), _auditEntry('store_updated', storeId, profile.name));
    await batch.commit();
  }

  // ------------------------------------------------ photographed supplier bills

  @override
  Stream<List<BillScan>> watchBillScans({int limit = 60}) =>
      (_latestBillScans[limit] ??= _latest(_billScans, BillScan.fromMap, dateOf: (b) => b.createdAt, limit: limit)).watch();
  final _latestBillScans = <int, LiveParts<BillScan>>{};

  @override
  Future<BillScan> createBillScan({required BillDraft draft, required String ocrText, Uint8List? jpeg}) async {
    if (jpeg != null && jpeg.length > maxImageBytes) {
      throw const OperationException(['The bill photo is too large. Take it again a little further away.']);
    }
    final ref = _billScans.doc();
    final scan = BillScan(
      id: ref.id,
      storeId: storeId,
      createdAt: DateTime.now(),
      createdBy: actor.uid,
      createdByName: actor.name,
      draft: draft,
      ocrText: ocrText,
      hasImage: jpeg != null,
    );
    final batch = _db.batch()..set(ref, scan.toMap());
    if (jpeg != null) {
      batch.set(_billImages.doc(ref.id), {'storeId': storeId, 'createdBy': actor.uid, 'jpeg': Blob(jpeg)});
    }
    await batch.commit();
    return scan;
  }

  @override
  Future<void> updateBillScanDraft(String id, BillDraft draft) =>
      _billScans.doc(id).update({'draft': draft.toMap()});

  @override
  Future<Uint8List?> billScanImage(String id) async {
    final snap = await _billImages.doc(id).get();
    final blob = snap.data()?['jpeg'];
    return blob is Blob ? blob.bytes : null;
  }

  @override
  Future<void> setBillScanStatus(String id, BillScanStatus status, {int receivedLines = 0}) async {
    if (status == BillScanStatus.received) requireManager(actor, 'receive a supplier bill');
    await _billScans.doc(id).update({
      'status': status.name,
      if (status == BillScanStatus.received) ...{
        'receivedLines': receivedLines,
        'receivedAt': DateTime.now(),
        'receivedByName': actor.name,
      },
    });
  }

  // ----------------------------------------------- phone → counter scanning

  @override
  Stream<List<ScanStation>> watchStations() =>
      _stations.snapshots().map((q) => q.docs.map((d) => ScanStation.fromMap(_read(d))).toList());

  @override
  Future<void> saveStation(ScanStation station) => _stations.doc(station.id).set(station.toMap());

  @override
  Future<void> sendScan(ScanEvent event) => _scanEvents.doc(event.id).set(event.toMap());

  @override
  Stream<List<ScanEvent>> watchScansFor(String stationId) =>
      _scansLately().map((list) => list.where((e) => e.stationId == stationId).toList());

  /// By time only and sorted out here: asking for time and counter together
  /// would need an index set up by hand in the console.
  /// The oldest first.
  Stream<List<ScanEvent>> _scansLately() => _lateScans.watch().map((all) => all.reversed.toList());
  late final _lateScans = _latest(_scanEvents, ScanEvent.fromMap,
      dateOf: (e) => e.scannedAt, field: 'scannedAt', since: () => startOfDay(DateTime.now().subtract(recentScans)));

  @override
  Stream<List<ScanEvent>> watchSentScans(String uid) =>
      _scansLately().map((list) => list.where((e) => e.createdBy == uid).toList());

  @override
  Future<void> markScanDone(String eventId) => _scanEvents.doc(eventId).update({'status': 'done'});

  @override
  Future<void> markScanCancelled(String eventId) => _scanEvents.doc(eventId).update({'status': 'cancelled'});

  @override
  String newId() => _store.collection('_ids').doc().id;

  @override
  void dispose() {}
}
