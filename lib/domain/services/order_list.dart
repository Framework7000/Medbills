import '../models/medicine.dart';
import '../models/purchase_record.dart';
import '../models/sale_invoice.dart';
import 'stock_summary.dart';

/// One medicine to order again: what is left, what sold lately, and how many
/// packs to ask for.
class OrderLine {
  final Medicine medicine;

  /// Sellable units in stock now.
  final int haveUnits;

  /// Units sold in the last [OrderList.salesDays] days.
  final int soldUnits;

  /// Packs suggested (the pharmacist can change it).
  final int packs;

  /// The distributor it was last bought from ('' if never bought here).
  final String distributor;

  const OrderLine({
    required this.medicine,
    required this.haveUnits,
    required this.soldUnits,
    required this.packs,
    required this.distributor,
  });

  int get unitsPerPack => medicine.unitsPerPack < 1 ? 1 : medicine.unitsPerPack;

  OrderLine withPacks(int packs) =>
      OrderLine(medicine: medicine, haveUnits: haveUnits, soldUnits: soldUnits, packs: packs, distributor: distributor);
}

/// The shortbook: medicines that are out of stock or below their minimum,
/// with a suggested quantity, grouped by the distributor they came from so
/// each order can go to the right person.
class OrderList {
  /// Sales over this many days set how much to order.
  static const salesDays = 30;

  static List<OrderLine> build({
    required Iterable<StockSummary> stock,
    required Iterable<SaleInvoice> sales,
    required Iterable<PurchaseRecord> purchases,
    required DateTime now,
  }) {
    final since = now.subtract(const Duration(days: salesDays));
    final sold = <String, int>{};
    for (final s in sales) {
      if (s.isCancelled || s.createdAt.isBefore(since)) continue;
      for (var i = 0; i < s.lines.length; i++) {
        final units = s.lines[i].quantity - s.returnedOf(i);
        if (units > 0) sold.update(s.lines[i].medicineId, (v) => v + units, ifAbsent: () => units);
      }
    }
    // The distributor of each medicine's latest purchase.
    final lastFrom = <String, PurchaseRecord>{};
    for (final p in purchases) {
      if (p.supplierName.trim().isEmpty) continue;
      final seen = lastFrom[p.medicineId];
      if (seen == null || p.createdAt.isAfter(seen.createdAt)) lastFrom[p.medicineId] = p;
    }

    final lines = <OrderLine>[];
    for (final s in stock) {
      final m = s.medicine;
      final have = s.sellableUnits;
      final soldUnits = sold[m.id] ?? 0;
      final low = s.isOutOfStock || s.isLowStock;
      // Out of stock but never sold and never bought here is a catalogue
      // entry, not something to reorder.
      if (!low || (soldUnits == 0 && m.minStock <= 0 && !lastFrom.containsKey(m.id) && s.batches.isEmpty)) continue;
      final perPack = m.unitsPerPack < 1 ? 1 : m.unitsPerPack;
      // Enough for the next month at last month's pace, and at least back
      // above the minimum; never less than one pack.
      final target = [soldUnits, m.minStock * 2, perPack].reduce((a, b) => a > b ? a : b);
      final need = target - have;
      final packs = need <= 0 ? 1 : (need + perPack - 1) ~/ perPack;
      lines.add(
        OrderLine(
          medicine: m,
          haveUnits: have,
          soldUnits: soldUnits,
          packs: packs,
          distributor: lastFrom[m.id]?.supplierName.trim() ?? '',
        ),
      );
    }
    // What sells most first; then by name.
    lines.sort((a, b) {
      final bySold = b.soldUnits.compareTo(a.soldUnits);
      return bySold != 0 ? bySold : a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase());
    });
    return lines;
  }

  /// Lines grouped by distributor, distributors in name order, "" (never
  /// bought here) last.
  static Map<String, List<OrderLine>> byDistributor(Iterable<OrderLine> lines) {
    final groups = <String, List<OrderLine>>{};
    for (final l in lines) {
      (groups[l.distributor] ??= []).add(l);
    }
    final keys = groups.keys.toList()
      ..sort(
        (a, b) => a.isEmpty
            ? 1
            : b.isEmpty
            ? -1
            : a.toLowerCase().compareTo(b.toLowerCase()),
      );
    return {for (final k in keys) k: groups[k]!};
  }

  /// The order as a WhatsApp message to the distributor.
  static String message({required String shopName, required String distributor, required List<OrderLine> lines}) {
    final b = StringBuffer()..writeln('*Order — $shopName*');
    if (distributor.isNotEmpty) b.writeln('To: $distributor');
    b.writeln();
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final pack = l.medicine.packSizeLabel.trim();
      b.writeln('${i + 1}. ${l.medicine.name} — ${l.packs}${pack.isEmpty ? '' : ' × $pack'}');
    }
    b
      ..writeln()
      ..write('Please confirm. Thank you.');
    return b.toString();
  }
}
