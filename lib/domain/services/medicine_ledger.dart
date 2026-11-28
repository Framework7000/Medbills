import '../models/purchase_record.dart';
import '../models/sale_invoice.dart';

/// One supplier's share of a medicine: how often and how much came from them.
class SupplierShare {
  const SupplierShare({required this.name, required this.times, required this.units, required this.lastAt});
  final String name; // '' when the supplier was not entered
  final int times;
  final int units;
  final DateTime lastAt;
}

/// A medicine's whole story in numbers: what came in (from whom), what went
/// out (how many bills, for how much), what came back, and what is left.
class MedicineLedger {
  const MedicineLedger({
    required this.purchases,
    required this.suppliers,
    required this.receivedUnits,
    required this.freeUnits,
    required this.soldUnits,
    required this.returnedUnits,
    required this.billCount,
    required this.soldPaise,
    required this.soldCostPaise,
    required this.batchesReceived,
  });

  /// This medicine's stock receipts, newest first.
  final List<PurchaseRecord> purchases;

  /// Who it came from, most units first.
  final List<SupplierShare> suppliers;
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
  }) {
    final mine = [for (final p in purchases) if (p.medicineId == medicineId) p]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final bySupplier = <String, SupplierShare>{};
    for (final p in mine) {
      final key = p.supplierName.trim();
      final seen = bySupplier[key.toUpperCase()];
      bySupplier[key.toUpperCase()] = SupplierShare(
        // The same supplier typed two ways: show the better-written name.
        name: seen == null || _capitals(key) > _capitals(seen.name) ? key : seen.name,
        times: (seen?.times ?? 0) + 1,
        units: (seen?.units ?? 0) + p.quantity,
        lastAt: seen == null || p.createdAt.isAfter(seen.lastAt) ? p.createdAt : seen.lastAt,
      );
    }
    final suppliers = bySupplier.values.toList()..sort((a, b) => b.units.compareTo(a.units));

    var sold = 0, returned = 0, bills = 0, paise = 0, cost = 0;
    for (final s in sales) {
      if (s.isCancelled) continue; // cancelled or replaced by an edit
      var onThisBill = false;
      for (var i = 0; i < s.lines.length; i++) {
        final l = s.lines[i];
        if (l.medicineId != medicineId || l.quantity <= 0) continue;
        onThisBill = true;
        final back = s.returnedOf(i).clamp(0, l.quantity);
        sold += l.quantity - back;
        returned += back;
        // Refund for returned units at the price this line was sold at.
        paise += l.lineTotalPaise - (l.lineTotalPaise * back / l.quantity).round();
        cost += l.costPaise - (l.costPaise * back / l.quantity).round();
      }
      if (onThisBill) bills++;
    }

    return MedicineLedger(
      purchases: mine,
      suppliers: suppliers,
      receivedUnits: mine.fold(0, (sum, p) => sum + p.quantity),
      freeUnits: mine.fold(0, (sum, p) => sum + p.freeQuantity),
      soldUnits: sold,
      returnedUnits: returned,
      billCount: bills,
      soldPaise: paise,
      soldCostPaise: cost,
      batchesReceived: {for (final p in mine) p.batchId}.length,
    );
  }

  static int _capitals(String s) => s.runes.where((r) => r >= 65 && r <= 90).length;
}
