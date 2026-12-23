import '../models/sale_invoice.dart';
import 'pack_units.dart';
import 'stock_summary.dart';

/// An old bill's medicines made ready for a new one: the same quantities,
/// from the stock there is now (at its present price). What can't be sold
/// again in full is said in words.
class SellAgain {
  const SellAgain({required this.items, required this.notes});

  /// What goes on the new bill, in the old bill's order.
  final List<({StockSummary stock, int units})> items;

  /// "Dolo 650: out of stock", "Pan 40: only 1 strip left"…
  final List<String> notes;

  static SellAgain plan(SaleInvoice sale, Map<String, StockSummary> index) {
    // One medicine can be on the bill from several batches; what was brought
    // back is not wanted again.
    final wanted = <String, int>{};
    final names = <String, String>{};
    for (final (i, line) in sale.lines.indexed) {
      final kept = line.quantity - sale.returnedOf(i);
      final units = index[line.medicineId]?.medicine.unitsNowFor(kept, line.unitsPerPack) ?? kept;
      wanted.update(line.medicineId, (v) => v + units, ifAbsent: () => units);
      names[line.medicineId] = line.name;
    }
    final items = <({StockSummary stock, int units})>[];
    final notes = <String>[];
    for (final MapEntry(key: id, value: units) in wanted.entries) {
      if (units <= 0) continue;
      final stock = index[id];
      final name = stock?.medicine.name ?? names[id]!;
      if (stock == null) {
        notes.add('$name: no longer in the stock list');
      } else if (!stock.medicine.scheduleType.isSellable) {
        notes.add('$name: its schedule must be set in Stock first');
      } else if (stock.isOutOfStock) {
        notes.add('$name: out of stock');
      } else {
        final left = stock.sellableUnits;
        if (left < units) {
          notes.add('$name: only ${PackUnits.describeFor(left, stock.medicine.unitsPerPack, stock.medicine.packSizeLabel)} left');
        }
        items.add((stock: stock, units: left < units ? left : units));
      }
    }
    return SellAgain(items: items, notes: notes);
  }
}
