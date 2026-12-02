import '../models/purchase_record.dart';
import '../models/sale_invoice.dart';
import '../models/sale_return.dart';

/// One supplier's share of a medicine: how often and how much came from them.
class SupplierShare {
  const SupplierShare({required this.name, required this.times, required this.units, required this.lastAt});
  final String name; // '' when the supplier was not entered
  final int times;
  final int units;
  final DateTime lastAt;
}

/// One calendar month of a medicine's life: what came in and what went out.
class MonthFigures {
  MonthFigures(this.year, this.month);
  final int year;
  final int month;
  int receivedUnits = 0; // paid + free
  int freeUnits = 0;
  int receipts = 0;
  int soldUnits = 0; // less what came back that month
  int returnedUnits = 0;
  int billCount = 0;
  int soldPaise = 0; // less refunds that month
  int soldCostPaise = 0;

  DateTime get start => DateTime(year, month);
  DateTime get end => DateTime(year, month + 1);
  int get profitPaise => soldPaise - soldCostPaise;
}

/// A medicine's whole story in numbers: what came in (from whom, when),
/// what went out (how many bills, for how much), what came back.
///
/// Sales are counted from the bill's date. A return (with or without its
/// bill) is counted on the day it was taken, like the day book: it lowers
/// the units and the money of that month.
class MedicineLedger {
  const MedicineLedger({
    required this.purchases,
    required this.sales,
    required this.suppliers,
    required this.months,
    required this.receivedUnits,
    required this.freeUnits,
    required this.soldUnits,
    required this.returnedUnits,
    required this.billCount,
    required this.soldPaise,
    required this.soldCostPaise,
    required this.batchesReceived,
  });

  /// This medicine's stock receipts in the period, newest first.
  final List<PurchaseRecord> purchases;

  /// The bills in the period that have this medicine on them, newest first.
  final List<SaleInvoice> sales;

  /// Who it came from in the period, most units first.
  final List<SupplierShare> suppliers;

  /// Every month there was anything, newest first (never narrowed to the period).
  final List<MonthFigures> months;

  final int receivedUnits; // paid + free
  final int freeUnits;

  /// Units sold, less what customers brought back.
  final int soldUnits;
  final int returnedUnits;

  /// Bills it was sold on (cancelled and replaced bills left out).
  final int billCount;

  /// What those bills charged for it, less refunds for returned units.
  final int soldPaise;

  /// The purchase cost of what was sold and kept (returns go back to stock).
  final int soldCostPaise;

  int get profitPaise => soldPaise - soldCostPaise;

  /// Different batches that came in.
  final int batchesReceived;

  static MedicineLedger build({
    required String medicineId,
    required Iterable<PurchaseRecord> purchases,
    required Iterable<SaleInvoice> sales,
    Iterable<SaleReturn> returns = const [],
    DateTime? from,
    DateTime? to,
  }) {
    bool inPeriod(DateTime d) => (from == null || !d.isBefore(from)) && (to == null || d.isBefore(to));

    final months = <int, MonthFigures>{};
    MonthFigures month(DateTime d) => months.putIfAbsent(d.year * 12 + d.month, () => MonthFigures(d.year, d.month));

    final mine = [for (final p in purchases) if (p.medicineId == medicineId) p]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    for (final p in mine) {
      final m = month(p.createdAt);
      m.receivedUnits += p.quantity;
      m.freeUnits += p.freeQuantity;
      m.receipts++;
    }

    final billsHere = <SaleInvoice>[];
    for (final s in sales) {
      if (s.isCancelled) continue; // cancelled or replaced by an edit
      var onThisBill = false;
      final m = month(s.createdAt);
      var cost = 0, units = 0, paise = 0;
      for (final l in s.lines) {
        if (l.medicineId != medicineId || l.quantity <= 0) continue;
        onThisBill = true;
        units += l.quantity;
        paise += l.lineTotalPaise;
        cost += l.costPaise;
      }
      if (!onThisBill) continue;
      m.soldUnits += units;
      m.soldPaise += paise;
      m.soldCostPaise += cost;
      m.billCount++;
      billsHere.add(s);
    }

    // Returns come off the month they were taken in.
    for (final r in returns) {
      for (final l in r.lines) {
        if (l.medicineId != medicineId) continue;
        final m = month(r.createdAt);
        m.soldUnits -= l.quantity;
        m.returnedUnits += l.quantity;
        m.soldPaise -= l.refundPaise;
        m.soldCostPaise -= l.costPaise;
      }
    }

    final inRange = [for (final p in mine) if (inPeriod(p.createdAt)) p];
    final bySupplier = <String, SupplierShare>{};
    for (final p in inRange) {
      final key = p.supplierName.trim();
      final seen = bySupplier[key.toUpperCase()];
      bySupplier[key.toUpperCase()] = SupplierShare(
        name: seen == null || _capitals(key) > _capitals(seen.name) ? key : seen.name,
        times: (seen?.times ?? 0) + 1,
        units: (seen?.units ?? 0) + p.quantity,
        lastAt: seen == null || p.createdAt.isAfter(seen.lastAt) ? p.createdAt : seen.lastAt,
      );
    }
    final suppliers = bySupplier.values.toList()..sort((a, b) => b.units.compareTo(a.units));

    final periodMonths = [
      for (final m in months.values)
        if ((from == null || m.end.isAfter(from)) && (to == null || m.start.isBefore(to))) m,
    ];
    final bills = [for (final s in billsHere) if (inPeriod(s.createdAt)) s]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return MedicineLedger(
      purchases: inRange,
      sales: bills,
      suppliers: suppliers,
      months: months.values.toList()..sort((a, b) => (b.year * 12 + b.month).compareTo(a.year * 12 + a.month)),
      receivedUnits: periodMonths.fold(0, (s, m) => s + m.receivedUnits),
      freeUnits: periodMonths.fold(0, (s, m) => s + m.freeUnits),
      soldUnits: periodMonths.fold(0, (s, m) => s + m.soldUnits),
      returnedUnits: periodMonths.fold(0, (s, m) => s + m.returnedUnits),
      billCount: periodMonths.fold(0, (s, m) => s + m.billCount),
      soldPaise: periodMonths.fold(0, (s, m) => s + m.soldPaise),
      soldCostPaise: periodMonths.fold(0, (s, m) => s + m.soldCostPaise),
      batchesReceived: {for (final p in inRange) p.batchId}.length,
    );
  }

  static int _capitals(String s) => s.runes.where((r) => r >= 65 && r <= 90).length;
}
