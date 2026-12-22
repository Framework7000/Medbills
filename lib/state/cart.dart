import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/batch.dart';
import '../domain/models/customer_credit.dart';
import '../domain/models/medicine.dart';
import '../domain/models/sale_invoice.dart';
import '../domain/models/sale_return.dart';
import '../domain/models/schedule_type.dart';
import '../domain/services/billing_calculator.dart';
import '../domain/services/checkout_engine.dart';
import '../domain/services/fefo_selector.dart';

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

  const CartState({
    this.lines = const [],
    this.returns = const [],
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
  }) {
    final newLines = lines ?? this.lines;
    return CartState(
      lines: newLines,
      returns: returns ?? this.returns,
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

  CheckoutRequest toRequest({PrescriptionRecord? prescription}) => CheckoutRequest(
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
  void loadForEdit(SaleInvoice sale, {Map<String, Medicine> medicines = const {}, CustomerCredit? creditCustomer}) {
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
      lines.add(CartLine(
        medicineId: l.medicineId,
        batchId: l.batchId,
        name: l.name,
        batchNumber: l.batchNumber,
        expiryDate: l.expiryDate,
        unitsPerPack: medicine?.unitsPerPack ?? l.unitsPerPack,
        quantity: units,
        mrpPaise: l.mrpPaise,
        gstRate: medicine?.gstRate ?? l.gstRate,
        scheduleType: medicine?.scheduleType ?? l.scheduleType,
        ratePaise: l.ratePaise < l.mrpPaise ? l.ratePaise : null,
      ));
    }
    final credit = sale.paymentMode == PaymentMode.credit;
    state = CartState(
      lines: lines,
      billDiscountPaise: sale.billDiscountPaise,
      paymentMode: credit && creditCustomer == null ? PaymentMode.cash : sale.paymentMode,
      customerName: sale.customerName == 'Walk-in Customer' ? '' : sale.customerName,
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

  void clear() => state = const CartState();

  /// [saved] is on record: takes it off the counter. Anything added while it
  /// was being saved (a scan from the phone or the counter's own scanner)
  /// stays, on a new bill: clearing everything would lose a medicine that
  /// was never billed. Returns how many lines stayed.
  int finish(CartState saved) {
    final sold = saved.unitsByBatch;
    final lines = [
      for (final l in state.lines)
        if (l.quantity > (sold[l.batchId] ?? 0)) l.withQuantity(l.quantity - (sold[l.batchId] ?? 0)),
    ];
    final returns = [
      for (final r in state.returns)
        if (!saved.returns.any((s) => identical(s, r))) r,
    ];
    state = CartState(lines: lines, returns: returns);
    return lines.length + returns.length;
  }

  /// A medicine the customer hands back on this bill.
  void addReturn(ReturnLine line) => state = state.copyWith(returns: [...state.returns, line]);

  void removeReturn(int index) {
    if (index < 0 || index >= state.returns.length) return;
    state = state.copyWith(returns: [...state.returns]..removeAt(index));
  }
}
