import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/purchase_record.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/medicine_ledger.dart';

import '../support/fixtures.dart';

void main() {
  SaleInvoice sale(String id, List<(String, int, int)> lines, {bool cancelled = false, List<int> returned = const []}) =>
      SaleInvoice(
        id: id,
        storeId: storeId,
        invoiceNumber: id,
        createdAt: DateTime(2026, 11, 20),
        createdBy: 'u',
        createdByName: 'U',
        customerName: 'A',
        customerPhone: '',
        paymentMode: PaymentMode.cash,
        status: cancelled ? SaleStatus.cancelled : SaleStatus.completed,
        returnedUnits: returned,
        lines: [
          for (final (med, units, paise) in lines)
            SaleLine(
              medicineId: med,
              batchId: 'b',
              name: med,
              batchNumber: 'B',
              expiryDate: DateTime(2028),
              hsnCode: '3004',
              gstRate: 5,
              scheduleType: ScheduleType.otc,
              unitsPerPack: 15,
              quantity: units,
              mrpPaise: 3360,
              lineTotalPaise: paise,
              costPaise: 50,
            ),
        ],
        slabs: BillingCalculator.summarise([const BillLine(lineTotalPaise: 100, gstRate: 5)]).slabs,
        grossPaise: 100,
        payablePaise: 100,
      );

  PurchaseRecord bought(String med, String supplier, String batch, int units, {int free = 0, required int day}) =>
      PurchaseRecord(
        id: 'p$med$supplier$batch$day',
        storeId: storeId,
        medicineId: med,
        medicineName: med,
        batchId: batch,
        batchNumber: batch,
        expiryDate: DateTime(2028),
        unitsPerPack: 15,
        quantity: units,
        freeQuantity: free,
        purchasePricePaise: 2400,
        mrpPaise: 3360,
        supplierName: supplier,
        supplierInvoiceNumber: 'GC$day',
        createdAt: DateTime(2026, 11, day),
        createdBy: 'u',
        createdByName: 'U',
      );

  test('where a medicine came from, how much was sold on how many bills, and what came back', () {
    final ledger = MedicineLedger.build(
      medicineId: 'dolo',
      purchases: [
        bought('dolo', 'Vandana Medical', 'A1', 150, free: 15, day: 2),
        bought('dolo', 'vandana medical ', 'A2', 300, day: 10),
        bought('dolo', 'R. P Associates', 'R1', 90, day: 15),
        bought('pan', 'Vandana Medical', 'P1', 999, day: 3), // another medicine
      ],
      sales: [
        sale('s1', [('dolo', 30, 6000), ('pan', 15, 1000)]),
        sale('s2', [('dolo', 15, 3000)], returned: [5]), // 5 tablets came back
        sale('s3', [('dolo', 60, 12000)], cancelled: true), // never counts
        sale('s4', [('pan', 15, 1000)]),
      ],
    );
    expect(ledger.purchases.map((p) => p.batchId), ['R1', 'A2', 'A1'], reason: 'newest first');
    expect(ledger.receivedUnits, 540);
    expect(ledger.freeUnits, 15);
    expect(ledger.batchesReceived, 3);
    expect(ledger.suppliers.map((s) => (s.name, s.times, s.units)), [('Vandana Medical', 2, 450), ('R. P Associates', 1, 90)],
        reason: 'the same supplier typed differently is one supplier');
    expect(ledger.billCount, 2);
    expect(ledger.soldUnits, 30 + 10);
    expect(ledger.returnedUnits, 5);
    expect(ledger.soldPaise, 6000 + 2000, reason: 'the refund for 5 of 15 tablets comes off');
    expect(ledger.soldCostPaise, 50 + 33, reason: 'cost of the returned tablets goes back to stock');
    expect(ledger.profitPaise, 8000 - 83);
  });

  test('a medicine never bought or sold has an empty story', () {
    final ledger = MedicineLedger.build(medicineId: 'x', purchases: const [], sales: const []);
    expect((ledger.receivedUnits, ledger.billCount, ledger.soldPaise), (0, 0, 0));
    expect(ledger.suppliers, isEmpty);
  });
}
