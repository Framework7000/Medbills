import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/purchase_record.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/medicine_ledger.dart';

import '../support/fixtures.dart';

void main() {
  SaleInvoice sale(String id, List<(String, int, int)> lines, {bool cancelled = false, DateTime? at}) =>
      SaleInvoice(
        id: id,
        storeId: storeId,
        invoiceNumber: id,
        createdAt: at ?? DateTime(2026, 11, 20),
        createdBy: 'u',
        createdByName: 'U',
        customerName: 'A',
        customerPhone: '',
        paymentMode: PaymentMode.cash,
        status: cancelled ? SaleStatus.cancelled : SaleStatus.completed,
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

  SaleReturn took(String med, int units, int refund, int cost, DateTime at, {String saleId = ''}) => SaleReturn(
        id: 'r$med$units$refund${at.millisecondsSinceEpoch}',
        storeId: storeId,
        saleId: saleId,
        invoiceNumber: saleId,
        customerName: 'A',
        lines: [
          ReturnLine(
              lineIndex: saleId.isEmpty ? -1 : 0,
              medicineId: med,
              batchId: 'b',
              name: med,
              batchNumber: 'B',
              unitsPerPack: 15,
              quantity: units,
              refundPaise: refund,
              costPaise: cost,
              gstRate: 5),
        ],
        refundMode: RefundMode.cash,
        reason: '',
        createdAt: at,
        createdBy: 'u',
        createdByName: 'U',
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

  final nov = DateTime(2026, 11);
  final dec = DateTime(2026, 12);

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
        sale('s2', [('dolo', 15, 3000)]),
        sale('s3', [('dolo', 60, 12000)], cancelled: true), // never counts
        sale('s4', [('pan', 15, 1000)]),
      ],
      // 5 tablets of s2 came back with the bill, and 15 more without any bill.
      returns: [
        took('dolo', 5, 1000, 33, DateTime(2026, 11, 22), saleId: 's2'),
        took('dolo', 15, 3360, 2400, DateTime(2026, 11, 25)),
        took('pan', 15, 1000, 500, DateTime(2026, 11, 25)),
      ],
    );
    expect(ledger.purchases.map((p) => p.batchId), ['R1', 'A2', 'A1'], reason: 'newest first');
    expect(ledger.receivedUnits, 540);
    expect(ledger.freeUnits, 15);
    expect(ledger.batchesReceived, 3);
    expect(ledger.suppliers.map((s) => (s.name, s.times, s.units)), [('Vandana Medical', 2, 450), ('R. P Associates', 1, 90)],
        reason: 'the same supplier typed differently is one supplier');
    expect(ledger.billCount, 2);
    expect(ledger.returnedUnits, 20);
    expect(ledger.soldUnits, 30 + 15 - 20, reason: 'sold less everything that came back, bill or no bill');
    expect(ledger.soldPaise, 6000 + 3000 - 1000 - 3360);
    expect(ledger.soldCostPaise, 100 - 33 - 2400);
  });

  test('month by month: came in, sold, bills and business per month; a month can be picked', () {
    final purchases = [
      bought('dolo', 'Vandana Medical', 'A1', 150, day: 2), // Nov
      bought('dolo', 'Vandana Medical', 'A2', 300, day: 28), // Nov
      PurchaseRecord(
        id: 'pdec',
        storeId: storeId,
        medicineId: 'dolo',
        medicineName: 'dolo',
        batchId: 'D1',
        batchNumber: 'D1',
        expiryDate: DateTime(2028),
        unitsPerPack: 15,
        quantity: 60,
        freeQuantity: 0,
        purchasePricePaise: 2400,
        mrpPaise: 3360,
        supplierName: 'R. P Associates',
        supplierInvoiceNumber: '',
        createdAt: DateTime(2026, 12, 1),
        createdBy: 'u',
        createdByName: 'U',
      ),
    ];
    final sales = [
      sale('n1', [('dolo', 30, 6000)], at: DateTime(2026, 11, 3)),
      sale('n2', [('dolo', 15, 3000)], at: DateTime(2026, 11, 30, 23, 59)),
      sale('d1', [('dolo', 45, 9000)], at: DateTime(2026, 12, 1)),
      sale('o1', [('dolo', 15, 3000)], at: DateTime(2026, 10, 31)),
    ];
    final all = MedicineLedger.build(medicineId: 'dolo', purchases: purchases, sales: sales);
    expect(all.months.map((m) => (m.year, m.month)), [(2026, 12), (2026, 11), (2026, 10)], reason: 'newest first');
    final novRow = all.months.firstWhere((m) => m.month == 11);
    expect((novRow.receivedUnits, novRow.receipts, novRow.soldUnits, novRow.billCount, novRow.soldPaise), (450, 2, 45, 2, 9000));
    expect(all.billCount, 4, reason: 'nothing is cut off: every bill counts');
    expect(all.soldUnits, 105);

    final november = MedicineLedger.build(medicineId: 'dolo', purchases: purchases, sales: sales, from: nov, to: dec);
    expect((november.receivedUnits, november.soldUnits, november.billCount, november.soldPaise), (450, 45, 2, 9000));
    expect(november.sales.map((s) => s.id), ['n2', 'n1'], reason: 'the last minute of the month is in; December 1 is not');
    expect(november.purchases, hasLength(2));
    expect(november.months, hasLength(3), reason: 'the month table is never narrowed');
    final december = MedicineLedger.build(medicineId: 'dolo', purchases: purchases, sales: sales, from: dec, to: DateTime(2027));
    expect((december.receivedUnits, december.soldUnits, december.billCount), (60, 45, 1));
    expect(december.suppliers.single.name, 'R. P Associates');
  });

  test('a medicine never bought or sold has an empty story', () {
    final ledger = MedicineLedger.build(medicineId: 'x', purchases: const [], sales: const []);
    expect((ledger.receivedUnits, ledger.billCount, ledger.soldPaise), (0, 0, 0));
    expect(ledger.suppliers, isEmpty);
  });
}
