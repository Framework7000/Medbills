import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/batch.dart';
import 'package:nuskha_pms/domain/models/medicine.dart';
import 'package:nuskha_pms/domain/services/stock_summary.dart';

import '../support/fixtures.dart';

/// What the counter showed before, worked out the long way.
List<StockSummary> plainly(Iterable<StockSummary> stock, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  bool begins(StockSummary s) => s.medicine.name.toLowerCase().startsWith(q);
  return (stock.where((s) {
    final m = s.medicine;
    return m.name.toLowerCase().contains(q) ||
        m.genericName.toLowerCase().contains(q) ||
        m.manufacturer.toLowerCase().contains(q) ||
        (m.barcode != null && m.barcode == query.trim());
  }).toList()
        ..sort((a, b) {
          if (a.isOutOfStock != b.isOutOfStock) return a.isOutOfStock ? 1 : -1;
          if (begins(a) != begins(b)) return begins(a) ? -1 : 1;
          return a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase());
        }))
      .take(40)
      .toList();
}

void main() {
  final now = DateTime(2026, 12, 26, 11, 20);
  final r = math.Random(5);
  const parts = ['Para', 'Dolo', 'pan', 'Cef', 'Azi', 'met', 'ol', 'ix', 'P', 'a'];
  final medicines = <Medicine>[
    for (var i = 0; i < 400; i++)
      medicine('m$i', name: '${parts[r.nextInt(10)]}${parts[r.nextInt(10)]} ${i.toString().padLeft(3, '0')}').copyWith(
        genericName: '${parts[r.nextInt(10)]}cetamol',
        manufacturer: '${parts[r.nextInt(10)]} Labs',
        barcode: i % 9 == 0 ? '89010$i' : null,
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final batches = <Batch>[
    for (final m in medicines)
      if (r.nextInt(4) > 0) batch(m.id, 'B1', expiry: DateTime(2028, 5, 31), quantity: r.nextInt(3) * 10),
  ];

  test('finds the same medicines in the same order as sorting them all', () {
    final stock = StockSummary.index(medicines, batches, now).values;
    for (final q in ['p', 'P', 'pa', 'para', 'dolo', 'cetamol', 'labs', ' met ', '0', '89010', '89010${medicines.length ~/ 9 * 9}', '890109', 'none such', '', '  ']) {
      expect(StockSearch.find(stock, q).map((s) => s.medicine.id), plainly(stock, q).map((s) => s.medicine.id), reason: '"$q"');
    }
  });

  test('a medicine nobody touched keeps its summary, any change makes a new one', () {
    final before = StockSummary.index(medicines, batches, now);
    final sold = batches.first.copyWith(quantity: batches.first.quantity + 3);
    final later = now.add(const Duration(minutes: 1));
    final after = StockSummary.index(medicines, [sold, ...batches.skip(1)], later, before: before);
    for (final m in medicines) {
      expect(identical(after[m.id], before[m.id]), m.id != sold.medicineId, reason: m.name);
    }
    expect(after[sold.medicineId]!.batches.single.quantity, sold.quantity);

    final renamed = medicines.first.copyWith(name: 'Another');
    expect(StockSummary.index([renamed, ...medicines.skip(1)], batches, now, before: before)[renamed.id]!.medicine.name, 'Another');
    // A batch more, a batch less.
    final more = StockSummary.index(medicines, [...batches, batch(batches.first.medicineId, 'B2', expiry: DateTime(2028, 6, 30))], now, before: before);
    expect(more[batches.first.medicineId]!.batches, hasLength(2));
    expect(StockSummary.index(medicines, batches.skip(1).toList(), now, before: before)[batches.first.medicineId]!.batches, isEmpty);
    // The next day everything is looked at again: a batch may have expired.
    final tomorrow = StockSummary.index(medicines, batches, now.add(const Duration(days: 1)), before: before);
    expect(medicines.where((m) => identical(tomorrow[m.id], before[m.id])), isEmpty);
  });
}
