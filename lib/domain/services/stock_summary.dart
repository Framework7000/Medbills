import '../models/batch.dart';
import '../models/medicine.dart';

/// Everything the screens need to know about one medicine's stock. It never
/// changes, so each answer is worked out once, when it is first asked for.
class StockSummary {
  final Medicine medicine;
  final List<Batch> batches; // FEFO order: nearest expiry first
  final DateTime asOf;

  StockSummary({required this.medicine, required List<Batch> batches, required this.asOf})
      : batches = List.unmodifiable(batches.toList()
          ..sort((a, b) {
            final c = a.expiryDate.compareTo(b.expiryDate);
            return c != 0 ? c : a.batchNumber.compareTo(b.batchNumber);
          }));

  static const expiringSoonDays = 90;

  late final List<Batch> sellableBatches = List.unmodifiable(batches.where((b) => b.isSellableAt(asOf)));

  late final int sellableUnits = sellableBatches.fold(0, (sum, b) => sum + b.quantity);

  late final int expiredUnits =
      batches.where((b) => b.isExpiredAt(asOf) && b.quantity > 0).fold(0, (sum, b) => sum + b.quantity);

  /// The batch FEFO would sell next.
  Batch? get nextBatch => sellableBatches.isEmpty ? null : sellableBatches.first;

  bool get isOutOfStock => sellableUnits == 0;

  bool get isLowStock => !isOutOfStock && sellableUnits <= medicine.minStock;

  late final bool hasExpiringSoon = sellableBatches.any((b) => b.daysToExpiry(asOf) <= expiringSoonDays);

  bool get hasExpiredStock => expiredUnits > 0;

  /// Its name in small letters, to sort and to search by.
  late final String nameKey = medicine.name.toLowerCase();

  /// Name, generic name and maker in small letters, each on a line of its
  /// own: a search for one never runs on into the next.
  late final String searchKey = '$nameKey\n${medicine.genericName.toLowerCase()}\n${medicine.manufacturer.toLowerCase()}';

  /// Builds a summary for every medicine, including those with no batches.
  /// Where nothing changed since [before] (the same day), that one is taken
  /// over with all it has worked out already.
  static Map<String, StockSummary> index(List<Medicine> medicines, List<Batch> batches, DateTime now,
      {Map<String, StockSummary>? before}) {
    final byMedicine = <String, List<Batch>>{};
    for (final b in batches) {
      (byMedicine[b.medicineId] ??= []).add(b);
    }
    return {
      for (final m in medicines)
        m.id: before?[m.id]?._if(m, byMedicine[m.id] ?? const [], now) ??
            StockSummary(medicine: m, batches: byMedicine[m.id] ?? const [], asOf: now),
    };
  }

  /// This one, if it says the same as a new one would.
  StockSummary? _if(Medicine m, List<Batch> all, DateTime now) {
    if (!identical(m, medicine) || all.length != batches.length) return null;
    if (now.day != asOf.day || now.month != asOf.month || now.year != asOf.year) return null;
    for (final b in all) {
      if (!batches.any((x) => identical(x, b))) return null;
    }
    return this;
  }
}

/// Finds medicines of the store by what is typed at the counter.
class StockSearch {
  StockSearch._();

  /// Those whose name, generic name or maker has [query] in it, or whose
  /// barcode it is: first what is in stock, and of that first what begins
  /// with it, each by name. At most [limit]. The [stock] comes sorted by
  /// name (see stockIndexProvider), so nothing is sorted here.
  static List<StockSummary> find(Iterable<StockSummary> stock, String query, {int limit = 40}) {
    final typed = query.trim(), q = typed.toLowerCase();
    if (q.isEmpty) return const [];
    final begins = <StockSummary>[], has = <StockSummary>[], gone = <StockSummary>[], goneHas = <StockSummary>[];
    for (final s in stock) {
      if (!s.searchKey.contains(q) && s.medicine.barcode != typed) continue;
      final first = s.nameKey.startsWith(q);
      final group = s.isOutOfStock ? (first ? gone : goneHas) : (first ? begins : has);
      if (group.length < limit) group.add(s);
      if (begins.length >= limit) break;
    }
    return begins.followedBy(has).followedBy(gone).followedBy(goneHas).take(limit).toList();
  }
}

/// What the stock on the shelves is worth, in paise.
class InventoryValue {
  final int costPaise; // at purchase rate — the money tied up in stock
  final int mrpPaise; // at MRP — what it sells for
  final int expiredCostPaise; // expired stock, at purchase rate (not counted above)
  final int batches; // batches with stock

  const InventoryValue({
    required this.costPaise,
    required this.mrpPaise,
    required this.expiredCostPaise,
    required this.batches,
  });

  int get marginPaise => mrpPaise - costPaise;

  static int _value(int perPackPaise, int units, int unitsPerPack) {
    final perPack = unitsPerPack < 1 ? 1 : unitsPerPack;
    return (perPackPaise * units * 2 + perPack) ~/ (perPack * 2);
  }

  /// Every batch with stock, at its own rate and MRP. Expired stock is kept
  /// apart because it can't be sold; blocked stock still counts (it is
  /// held, not gone).
  static InventoryValue of(Iterable<StockSummary> stock) {
    var cost = 0, mrp = 0, expired = 0, count = 0;
    for (final s in stock) {
      for (final b in s.batches) {
        if (b.quantity <= 0) continue;
        count++;
        final c = _value(b.purchasePricePaise, b.quantity, s.medicine.unitsPerPack);
        if (b.isExpiredAt(s.asOf)) {
          expired += c;
        } else {
          cost += c;
          mrp += _value(b.mrpPaise, b.quantity, s.medicine.unitsPerPack);
        }
      }
    }
    return InventoryValue(costPaise: cost, mrpPaise: mrp, expiredCostPaise: expired, batches: count);
  }
}
