import '../models/sale_invoice.dart';
import '../models/sale_return.dart';

/// One medicine's sales over a period: what went out, for how much.
class MedicineSale {
  const MedicineSale({
    required this.medicineId,
    required this.name,
    required this.perPack,
    required this.units,
    required this.bills,
    required this.valuePaise,
    required this.costPaise,
  });
  final String medicineId;
  final String name;
  final int perPack;

  /// Units sold, less what customers brought back in the period.
  final int units;
  final int bills;

  /// What the bills charged for it, less refunds in the period.
  final int valuePaise;

  /// Purchase cost of what was sold and kept.
  final int costPaise;

  int get profitPaise => valuePaise - costPaise;
}

/// Every medicine sold in a period, with returns taken off — the full list
/// behind the Reports "Top medicines" card.
class MedicineSales {
  static List<MedicineSale> build(Iterable<SaleInvoice> sales, {Iterable<SaleReturn> returns = const []}) {
    final rows = <String, _Row>{};
    _Row row(String id, String name, int perPack) => rows.putIfAbsent(id, () => _Row(id, name, perPack));

    for (final s in sales) {
      if (s.isCancelled) continue; // cancelled, or replaced by an edit
      final seen = <String>{};
      for (final l in s.lines) {
        if (l.quantity <= 0) continue;
        final r = row(l.medicineId, l.name, l.unitsPerPack);
        r.units += l.quantity;
        r.value += l.lineTotalPaise;
        r.cost += l.costPaise;
        if (seen.add(l.medicineId)) r.bills++;
      }
    }
    for (final ret in returns) {
      for (final l in ret.lines) {
        final r = row(l.medicineId, l.name, l.unitsPerPack);
        r.units -= l.quantity;
        r.value -= l.refundPaise;
        r.cost -= l.costPaise;
      }
    }
    return [
      for (final r in rows.values)
        if (r.units > 0 || r.value > 0)
          MedicineSale(
            medicineId: r.id,
            name: r.name,
            perPack: r.perPack,
            units: r.units,
            bills: r.bills,
            valuePaise: r.value,
            costPaise: r.cost,
          ),
    ];
  }

  static List<MedicineSale> byAmount(List<MedicineSale> rows) =>
      [...rows]..sort((a, b) => b.valuePaise.compareTo(a.valuePaise));

  /// Most sold first: whole packs (so a bottle and a strip compare fairly),
  /// then units.
  static List<MedicineSale> byUnits(List<MedicineSale> rows) => [...rows]..sort((a, b) {
      final p = (b.units / b.perPack.clamp(1, 1 << 30)).compareTo(a.units / a.perPack.clamp(1, 1 << 30));
      return p != 0 ? p : b.units.compareTo(a.units);
    });

  static List<MedicineSale> byName(List<MedicineSale> rows) =>
      [...rows]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  static List<MedicineSale> search(List<MedicineSale> rows, String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ? rows : [for (final r in rows) if (r.name.toLowerCase().contains(q)) r];
  }
}

class _Row {
  _Row(this.id, this.name, this.perPack);
  final String id;
  final String name;
  final int perPack;
  int units = 0;
  int bills = 0;
  int value = 0;
  int cost = 0;
}
