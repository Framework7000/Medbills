import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/batch.dart';
import '../domain/models/customer_credit.dart';
import '../domain/models/date_value.dart';
import '../domain/models/medicine.dart';
import '../domain/models/sale_invoice.dart';
import '../domain/models/sale_return.dart';
import '../domain/models/schedule_type.dart';
import '../domain/services/billing_calculator.dart';
import '../domain/services/checkout_engine.dart';
import '../domain/services/fefo_selector.dart';
import '../domain/services/stock_summary.dart';

/// One bill line on this device's counter: a quantity from one batch.
/// The backend re-prices and re-validates every line at checkout.
class CartLine {
  final String medicineId;
  final String batchId;
  final String name;
  final String batchNumber;
  final DateTime expiryDate;
  final int unitsPerPack;
  final int quantity; // base units
  final int mrpPaise; // per pack
  final double gstRate;
  final ScheduleType scheduleType;
  /// Price per pack when sold below MRP; null = MRP.
  final int? ratePaise;

  const CartLine({
    required this.medicineId,
    required this.batchId,
    required this.name,
    required this.batchNumber,
    required this.expiryDate,
    required this.unitsPerPack,
    required this.quantity,
    required this.mrpPaise,
    required this.gstRate,
    required this.scheduleType,
    this.ratePaise,
  });

  int get effectiveRatePaise => ratePaise ?? mrpPaise;
  bool get isDiscounted => ratePaise != null && ratePaise! < mrpPaise;

  /// This line at full MRP.
  int get mrpLinePaise => BillingCalculator.linePaise(
        mrpPaisePerPack: mrpPaise,
        unitsPerPack: unitsPerPack,
        quantityUnits: quantity,
      );

  /// This line at the price being charged (before any bill discount).
  int get lineTotalPaise => ratePaise == null || ratePaise == mrpPaise
      ? mrpLinePaise
      : BillingCalculator.linePaise(mrpPaisePerPack: ratePaise!, unitsPerPack: unitsPerPack, quantityUnits: quantity);

  CartLine withRate(int? rate) => CartLine(
        medicineId: medicineId,
        batchId: batchId,
        name: name,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        unitsPerPack: unitsPerPack,
        quantity: quantity,
        mrpPaise: mrpPaise,
        gstRate: gstRate,
        scheduleType: scheduleType,
        ratePaise: rate == null || rate >= mrpPaise ? null : rate,
      );

  CartLine withQuantity(int units) => CartLine(
        medicineId: medicineId,
        batchId: batchId,
        name: name,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        unitsPerPack: unitsPerPack,
        quantity: units,
        mrpPaise: mrpPaise,
        gstRate: gstRate,
        scheduleType: scheduleType,
        ratePaise: ratePaise,
      );

  /// This line at what the stock says now: a bill that waited (on hold, or
  /// while the app was closed) must show the price the sale will be saved
  /// at, and that is always the batch's present MRP.
  CartLine asInStock(Medicine medicine, Batch batch) {
    if (batch.mrpPaise == mrpPaise &&
        medicine.gstRate == gstRate &&
        medicine.scheduleType == scheduleType &&
        medicine.unitsPerPack == unitsPerPack &&
        medicine.name == name &&
        batch.batchNumber == batchNumber &&
        batch.expiryDate == expiryDate) {
      return this;
    }
    return CartLine(
      medicineId: medicineId,
      batchId: batchId,
      name: medicine.name,
      batchNumber: batch.batchNumber,
      expiryDate: batch.expiryDate,
      unitsPerPack: medicine.unitsPerPack,
      quantity: medicine.unitsNowFor(quantity, unitsPerPack),
      mrpPaise: batch.mrpPaise,
      gstRate: medicine.gstRate,
      scheduleType: medicine.scheduleType,
      ratePaise: ratePaise == null || ratePaise! >= batch.mrpPaise ? null : ratePaise,
    );
  }

  Map<String, dynamic> toMap() => {
        'medicineId': medicineId,
        'batchId': batchId,
        'name': name,
        'batchNumber': batchNumber,
        'expiry': expiryDate.millisecondsSinceEpoch,
        'unitsPerPack': unitsPerPack,
        'quantity': quantity,
        'mrpPaise': mrpPaise,
        'gstRate': gstRate,
        'schedule': scheduleType.name,
        if (ratePaise != null) 'ratePaise': ratePaise,
      };

  factory CartLine.fromMap(Map<String, dynamic> m) => CartLine(
        medicineId: readString(m['medicineId']),
        batchId: readString(m['batchId']),
        name: readString(m['name']),
        batchNumber: readString(m['batchNumber']),
        expiryDate: readDate(m['expiry']) ?? DateTime(2000),
        unitsPerPack: readInt(m['unitsPerPack'], 1),
        quantity: readInt(m['quantity']),
        mrpPaise: readInt(m['mrpPaise']),
        gstRate: readDouble(m['gstRate']),
        scheduleType: ScheduleType.values.asNameMap()[m['schedule']] ?? ScheduleType.unknown,
        ratePaise: m['ratePaise'] == null ? null : readInt(m['ratePaise']),
      );
}

class CartState {
  final List<CartLine> lines;
  final PaymentMode paymentMode;
  final String customerName;
  final String customerPhone;
  final CustomerCredit? creditCustomer;
  /// Rupees off the whole bill (spread over the lines at checkout).
  final int billDiscountPaise;
  /// Cash + UPI: the cash received; the rest of the bill is UPI.
  final int cashPaise;
  /// The completed bill being edited on this cart (null for a new bill).
  final SaleInvoice? editing;
  /// While editing: units of each batch that the bill being edited already
  /// holds — they go back to stock when it is saved, so they can be sold
  /// on the corrected bill.
  final Map<String, int> heldUnits;
  /// Medicines the customer hands back while this bill is made: they go
  /// back to stock and their value comes off what the customer pays.
  final List<ReturnLine> returns;
  /// What each phone scan put on this bill (units by batch), so that an
  /// Undo on the phone takes back exactly that.
  final Map<String, Map<String, int>> scans;
  /// A bill that was on the counter when the app closed: when it was last
  /// touched. Null again as soon as it is touched.
  final DateTime? broughtBackAt;
  /// The record this bill is saved under, from the first try on. Every later
  /// try uses it too, so one that got through without an answer is found
  /// instead of being billed a second time.
  final String? saleId;

  const CartState({
    this.lines = const [],
    this.returns = const [],
    this.scans = const {},
    this.broughtBackAt,
    this.saleId,
    this.billDiscountPaise = 0,
    this.paymentMode = PaymentMode.cash,
    this.customerName = '',
    this.customerPhone = '',
    this.creditCustomer,
    this.cashPaise = 0,
    this.editing,
    this.heldUnits = const {},
  });

  /// The UPI part of a Cash + UPI bill.
  int get upiPaise => summary.payablePaise - cashPaise;

  /// Value of the medicines handed back on this bill.
  int get returnPaise => returns.fold(0, (s, r) => s + r.refundPaise);

  /// What the customer pays: the bill less what they handed back (negative:
  /// money goes back to them).
  int get toPayPaise => summary.payablePaise - returnPaise;

  /// Anything on the counter: medicines sold or handed back.
  bool get hasAnything => lines.isNotEmpty || returns.isNotEmpty;

  /// Units of [batchId] this cart may sell beyond the batch's stock (see [heldUnits]).
  int heldOf(String batchId) => heldUnits[batchId] ?? 0;

  bool get isEmpty => lines.isEmpty;

  /// Sum of the lines at their prices, before the bill discount.
  int get subtotalPaise => lines.fold(0, (s, l) => s + l.lineTotalPaise);

  /// The lines at full MRP.
  int get mrpTotalPaise => lines.fold(0, (s, l) => s + l.mrpLinePaise);

  /// The bill discount that will actually apply (ignored if it's not less
  /// than the bill, exactly as the checkout does).
  int get appliedBillDiscountPaise =>
      billDiscountPaise > 0 && billDiscountPaise < subtotalPaise ? billDiscountPaise : 0;

  /// What each line will be charged, after the bill discount.
  List<int> get netLineTotals {
    final totals = [for (final l in lines) l.lineTotalPaise];
    final discount = appliedBillDiscountPaise;
    if (discount == 0) return totals;
    final shares = BillingCalculator.spread(discount, totals);
    return [for (var i = 0; i < totals.length; i++) totals[i] - shares[i]];
  }

  /// Everything taken off MRP (line prices and bill discount).
  int get totalDiscountPaise => mrpTotalPaise - subtotalPaise + appliedBillDiscountPaise;

  BillSummary get summary {
    final net = netLineTotals;
    return BillingCalculator.summarise([
      for (var i = 0; i < lines.length; i++) BillLine(lineTotalPaise: net[i], gstRate: lines[i].gstRate),
    ]);
  }

  Map<String, int> get unitsByBatch {
    final map = <String, int>{};
    for (final l in lines) {
      map.update(l.batchId, (v) => v + l.quantity, ifAbsent: () => l.quantity);
    }
    return map;
  }

  Set<ScheduleType> get schedules => lines.map((l) => l.scheduleType).toSet();

  CartState copyWith({
    List<CartLine>? lines,
    List<ReturnLine>? returns,
    PaymentMode? paymentMode,
    String? customerName,
    String? customerPhone,
    CustomerCredit? creditCustomer,
    bool clearCreditCustomer = false,
    int? billDiscountPaise,
    int? cashPaise,
    Map<String, Map<String, int>>? scans,
    String? saleId,
  }) {
    final newLines = lines ?? this.lines;
    return CartState(
      lines: newLines,
      returns: returns ?? this.returns,
      scans: scans ?? this.scans,
      saleId: saleId ?? this.saleId,
      // An empty bill has no discount.
      billDiscountPaise: newLines.isEmpty ? 0 : billDiscountPaise ?? this.billDiscountPaise,
      paymentMode: paymentMode ?? this.paymentMode,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      creditCustomer: clearCreditCustomer ? null : creditCustomer ?? this.creditCustomer,
      cashPaise: cashPaise ?? this.cashPaise,
      editing: editing,
      heldUnits: heldUnits,
    );
  }

  /// This bill at the prices the stock has now (see [CartLine.asInStock]);
  /// itself when nothing differs.
  CartState asInStock(Map<String, StockSummary> index) {
    var changed = false;
    final now = [
      for (final l in lines)
        () {
          final stock = index[l.medicineId];
          final batch = stock?.batches.where((b) => b.id == l.batchId).firstOrNull;
          final line = batch == null ? l : l.asInStock(stock!.medicine, batch);
          changed = changed || !identical(line, l);
          return line;
        }(),
    ];
    if (!changed) return this;
    return CartState(
      lines: now,
      returns: returns,
      scans: scans,
      broughtBackAt: broughtBackAt,
      saleId: saleId,
      billDiscountPaise: billDiscountPaise,
      paymentMode: paymentMode,
      customerName: customerName,
      customerPhone: customerPhone,
      creditCustomer: creditCustomer,
      cashPaise: cashPaise,
      editing: editing,
      heldUnits: heldUnits,
    );
  }

  /// Whether [sale] says what this bill says. It doesn't when the bill was
  /// changed after a try that got through without an answer.
  bool isOnRecordAs(SaleInvoice sale) =>
      mapEquals(unitsByBatch, sale.unitsByBatch) &&
      summary.payablePaise == sale.payablePaise &&
      paymentMode == sale.paymentMode;

  /// For keeping on this device only (never sent anywhere). A bill being
  /// edited is not kept: it is already on record.
  Map<String, dynamic> toMap() => {
        'lines': [for (final l in lines) l.toMap()],
        'returns': [for (final r in returns) r.toMap()],
        'billDiscountPaise': billDiscountPaise,
        'paymentMode': paymentMode.name,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'cashPaise': cashPaise,
        if (saleId != null) 'saleId': saleId,
        if (creditCustomer != null)
          'creditCustomer': {...creditCustomer!.toMap(), 'createdAt': creditCustomer!.createdAt.millisecondsSinceEpoch},
      };

  factory CartState.fromMap(Map<String, dynamic> m, {DateTime? broughtBackAt}) {
    List<Map<String, dynamic>> maps(Object? list) =>
        [for (final e in (list as List?) ?? const []) Map<String, dynamic>.from(e as Map)];
    final credit = m['creditCustomer'];
    return CartState(
      lines: maps(m['lines']).map(CartLine.fromMap).where((l) => l.quantity > 0 && l.batchId.isNotEmpty).toList(),
      returns: maps(m['returns']).map(ReturnLine.fromMap).where((r) => r.quantity > 0).toList(),
      billDiscountPaise: readInt(m['billDiscountPaise']),
      paymentMode: PaymentMode.fromString(m['paymentMode'] as String?),
      customerName: readString(m['customerName']),
      customerPhone: readString(m['customerPhone']),
      cashPaise: readInt(m['cashPaise']),
      creditCustomer: credit is Map ? CustomerCredit.fromMap(Map<String, dynamic>.from(credit)) : null,
      broughtBackAt: broughtBackAt,
      saleId: m['saleId'] as String?,
    );
  }

  CheckoutRequest toRequest({PrescriptionRecord? prescription}) => CheckoutRequest(
        saleId: saleId,
        lines: [
          for (final l in lines)
            CheckoutLineRequest(
              medicineId: l.medicineId,
              batchId: l.batchId,
              quantity: l.quantity,
              ratePaise: l.isDiscounted ? l.ratePaise : null,
            ),
        ],
        billDiscountPaise: appliedBillDiscountPaise,
        cashPaise: paymentMode == PaymentMode.split ? cashPaise : 0,
        paymentMode: paymentMode,
        customerName: customerName,
        customerPhone: customerPhone,
        customerId: paymentMode == PaymentMode.credit ? creditCustomer?.id : null,
        prescription: prescription,
      );
}

class CartNotifier extends StateNotifier<CartState> {
  CartNotifier() : super(const CartState());

  /// Adds [units] of [medicine], taking nearest-expiry batches first and
  /// skipping units already on this bill. Throws [InsufficientStockException].
  /// Returns the units taken from each batch.
  Map<String, int> addMedicine(Medicine medicine, List<Batch> batches, int units, {DateTime? now}) {
    final allocations = FefoSelector.selectBatches(
      batches: [
        for (final b in batches) state.heldOf(b.id) > 0 ? b.copyWith(quantity: b.quantity + state.heldOf(b.id)) : b,
      ],
      requestedQty: units,
      reserved: state.unitsByBatch,
      now: now,
    );
    final lines = [...state.lines];
    for (final a in allocations) {
      final index = lines.indexWhere((l) => l.batchId == a.batch.id);
      if (index >= 0) {
        lines[index] = lines[index].withQuantity(lines[index].quantity + a.quantity);
      } else {
        lines.add(CartLine(
          medicineId: medicine.id,
          batchId: a.batch.id,
          name: medicine.name,
          batchNumber: a.batch.batchNumber,
          expiryDate: a.batch.expiryDate,
          unitsPerPack: medicine.unitsPerPack,
          quantity: a.quantity,
          mrpPaise: a.batch.mrpPaise,
          gstRate: medicine.gstRate,
          scheduleType: medicine.scheduleType,
        ));
      }
    }
    state = state.copyWith(lines: lines);
    return {for (final a in allocations) a.batch.id: a.quantity};
  }

  /// Sets a line's quantity, capped by what that batch currently holds
  /// (plus, while editing a bill, what that bill already has of it).
  /// Returns false (and changes nothing) if [units] exceeds [available].
  bool setQuantity(int index, int units, {required int available}) {
    if (index < 0 || index >= state.lines.length) return false;
    if (units <= 0) {
      remove(index);
      return true;
    }
    if (units > available) return false;
    final lines = [...state.lines];
    lines[index] = lines[index].withQuantity(units);
    state = state.copyWith(lines: lines);
    return true;
  }

  void remove(int index) {
    if (index < 0 || index >= state.lines.length) return;
    state = state.copyWith(lines: [...state.lines]..removeAt(index));
  }

  /// Remembers what phone scan [eventId] put on this bill.
  void noteScan(String eventId, Map<String, int> applied) =>
      state = state.copyWith(scans: {...state.scans, eventId: applied});

  /// The phone took scan [eventId] back: what it added comes off again.
  /// False when it isn't on this bill.
  bool undoScan(String eventId) {
    final applied = state.scans[eventId];
    if (applied == null) return false;
    applied.forEach(removeUnits);
    state = state.copyWith(scans: {...state.scans}..remove(eventId));
    return true;
  }

  /// Shows the prices the stock has now: what the sale will be saved at.
  void followStock(Map<String, StockSummary> index) {
    if (state.isEmpty || state.editing != null) return;
    final now = state.asInStock(index);
    if (!identical(now, state)) state = now;
  }

  /// Puts [bill] on the counter in place of what is there.
  void load(CartState bill) => state = bill;

  /// Takes the bill off the counter as it stands (to be put on hold).
  CartState takeOff() {
    final bill = state;
    state = const CartState();
    return bill;
  }

  /// Reverses exactly what one earlier scan added to [batchId] — used to
  /// undo a remote scan the sender cancelled, without touching anything
  /// else someone may have added to that same line since.
  void removeUnits(String batchId, int units) {
    final index = state.lines.indexWhere((l) => l.batchId == batchId);
    if (index < 0) return;
    final left = state.lines[index].quantity - units;
    if (left <= 0) {
      remove(index);
    } else {
      final lines = [...state.lines];
      lines[index] = lines[index].withQuantity(left);
      state = state.copyWith(lines: lines);
    }
  }

  /// Sells line [index] at [ratePaise] per pack (null or ≥ MRP = MRP).
  void setLineRate(int index, int? ratePaise) {
    if (index < 0 || index >= state.lines.length) return;
    final lines = [...state.lines];
    lines[index] = lines[index].withRate(ratePaise);
    state = state.copyWith(lines: lines);
  }

  /// Rupees off the whole bill; 0 removes it.
  void setBillDiscount(int paise) {
    state = state.copyWith(billDiscountPaise: paise < 0 ? 0 : paise);
  }

  void setPaymentMode(PaymentMode mode) {
    state = state.copyWith(paymentMode: mode, clearCreditCustomer: mode != PaymentMode.credit);
  }

  /// Cash + UPI: the cash received (the rest is UPI).
  void setCashPart(int paise) => state = state.copyWith(cashPaise: paise < 0 ? 0 : paise);

  /// Puts a completed bill on this cart to be corrected: its lines (same
  /// batches and prices), discount, customer and payment. [medicines]
  /// converts quantities if a pack size changed since; [creditCustomer] is
  /// the udhaar account, if it was an udhaar bill.
  ///
  /// The corrected bill is checked against the MRP each batch has now
  /// ([batches]). Where that went up since, the line keeps the price the
  /// customer paid (now below MRP), so correcting a name never changes the
  /// amount; where it went down, the lower MRP is what may be charged.
  void loadForEdit(
    SaleInvoice sale, {
    Map<String, Medicine> medicines = const {},
    Map<String, Batch> batches = const {},
    CustomerCredit? creditCustomer,
  }) {
    final held = <String, int>{};
    final lines = <CartLine>[];
    for (final l in sale.lines) {
      final medicine = medicines[l.medicineId];
      final units = medicine?.unitsNowFor(l.quantity, l.unitsPerPack) ?? l.quantity;
      held.update(l.batchId, (v) => v + units, ifAbsent: () => units);
      final index = lines.indexWhere((x) => x.batchId == l.batchId);
      if (index >= 0) {
        lines[index] = lines[index].withQuantity(lines[index].quantity + units);
        continue;
      }
      final mrp = batches[l.batchId]?.mrpPaise ?? l.mrpPaise;
      lines.add(CartLine(
        medicineId: l.medicineId,
        batchId: l.batchId,
        name: l.name,
        batchNumber: l.batchNumber,
        expiryDate: l.expiryDate,
        unitsPerPack: medicine?.unitsPerPack ?? l.unitsPerPack,
        quantity: units,
        mrpPaise: mrp,
        gstRate: medicine?.gstRate ?? l.gstRate,
        scheduleType: medicine?.scheduleType ?? l.scheduleType,
        ratePaise: l.ratePaise < mrp ? l.ratePaise : null,
      ));
    }
    final credit = sale.paymentMode == PaymentMode.credit;
    state = CartState(
      lines: lines,
      billDiscountPaise: sale.billDiscountPaise,
      paymentMode: credit && creditCustomer == null ? PaymentMode.cash : sale.paymentMode,
      customerName: sale.customerName == SaleInvoice.walkIn ? '' : sale.customerName,
      customerPhone: sale.customerPhone,
      creditCustomer: credit ? creditCustomer : null,
      cashPaise: sale.cashPaise,
      editing: sale,
      heldUnits: held,
    );
  }

  void setCustomer({String? name, String? phone}) {
    state = state.copyWith(customerName: name, customerPhone: phone);
  }

  void setCreditCustomer(CustomerCredit? customer) {
    state = customer == null
        ? state.copyWith(clearCreditCustomer: true)
        : state.copyWith(
            creditCustomer: customer,
            customerName: customer.name,
            customerPhone: customer.phoneNumber,
          );
  }

  bool get hasAnything => state.hasAnything;

  /// The bill as it stands.
  CartState get bill => state;

  /// The sale of this bill is being saved right now.
  bool get saving => _saving;
  bool _saving = false;

  /// Keeps the bill on this device as it changes; set by [cartProvider].
  Future<void> Function(CartState bill)? keep;

  /// The sale is about to be saved: gives the bill its record id, unless an
  /// earlier try did, and sees that id kept on the device first. If the app
  /// closes in the middle, the bill comes back with it, and completing it
  /// again finds the sale. Returns that id.
  Future<String> startSaving(String Function() newId) async {
    _saving = true;
    final id = state.saleId ?? newId();
    if (state.saleId == null) state = state.copyWith(saleId: id);
    // A slow disk may not keep the customer waiting.
    await keep?.call(state).timeout(const Duration(seconds: 2), onTimeout: () {});
    return id;
  }

  /// It could not be saved, or the answer never came: the bill stays.
  void savingFailed() => _saving = false;

  void clear() => state = const CartState();

  /// [saved] is on record: takes it off the counter. Anything added while it
  /// was being saved (a scan from the phone or the counter's own scanner)
  /// stays, on a new bill: clearing everything would lose a medicine that
  /// was never billed. Returns how many lines stayed.
  ///
  /// [sale] is the record itself: when an earlier try had got through, what
  /// was added to the bill after that isn't on it, and stays too.
  int finish(CartState saved, [SaleInvoice? sale]) {
    _saving = false;
    final sold = sale?.unitsByBatch ?? saved.unitsByBatch;
    final lines = [
      for (final l in state.lines)
        if (l.quantity > (sold[l.batchId] ?? 0)) l.withQuantity(l.quantity - (sold[l.batchId] ?? 0)),
    ];
    final returns = [
      for (final r in state.returns)
        if (!saved.returns.any((s) => identical(s, r))) r,
    ];
    // A phone scan whose medicine stays can still be taken back.
    final left = {for (final l in lines) l.batchId: l.quantity};
    final scans = <String, Map<String, int>>{};
    for (final scan in state.scans.entries.toList().reversed) {
      if (!scan.value.entries.every((e) => (left[e.key] ?? 0) >= e.value)) continue;
      scan.value.forEach((batch, units) => left[batch] = left[batch]! - units);
      scans[scan.key] = scan.value;
    }
    state = CartState(lines: lines, returns: returns, scans: scans);
    return lines.length + returns.length;
  }

  /// A medicine the customer hands back on this bill.
  void addReturn(ReturnLine line) => state = state.copyWith(returns: [...state.returns, line]);

  void removeReturn(int index) {
    if (index < 0 || index >= state.returns.length) return;
    state = state.copyWith(returns: [...state.returns]..removeAt(index));
  }
}
