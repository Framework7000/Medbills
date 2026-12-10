import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/medicine_sales.dart';

import '../support/fixtures.dart';

void main() {
  SaleLine line(String med, int units, int paise, {int perPack = 15, int cost = 100}) => SaleLine(
        medicineId: med,
        batchId: 'b',
        name: med.toUpperCase(),
        batchNumber: 'B',
        expiryDate: DateTime(2028),
        hsnCode: '3004',
        gstRate: 5,
        scheduleType: ScheduleType.otc,
        unitsPerPack: perPack,
        quantity: units,
        mrpPaise: 3360,
        lineTotalPaise: paise,
        costPaise: cost,
      );

  SaleInvoice sale(String id, List<SaleLine> lines, {bool cancelled = false}) => SaleInvoice(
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
        lines: lines,
        slabs: BillingCalculator.summarise([const BillLine(lineTotalPaise: 100, gstRate: 5)]).slabs,
        grossPaise: 100,
        payablePaise: 100,
      );

  SaleReturn back(String med, int units, int refund, int cost) => SaleReturn(
        id: 'r$med',
        storeId: storeId,
        saleId: '',
        invoiceNumber: '',
        customerName: 'A',
        lines: [
          ReturnLine(
              lineIndex: -1, medicineId: med, batchId: 'b', name: med.toUpperCase(), batchNumber: 'B',
              unitsPerPack: 15, quantity: units, refundPaise: refund, costPaise: cost, gstRate: 5),
        ],
        refundMode: RefundMode.cash,
        reason: '',
        createdAt: DateTime(2026, 11, 22),
        createdBy: 'u',
        createdByName: 'U',
      );

  final sales = [
    sale('s1', [line('dolo', 30, 6000), line('pan', 15, 1000, perPack: 1, cost: 600)]),
    sale('s2', [line('dolo', 15, 3000), line('dolo', 15, 3000)]), // same medicine twice on one bill = one bill
    sale('s3', [line('dolo', 60, 12000)], cancelled: true), // never counts
    sale('s4', [line('aqua', 310, 1657089, perPack: 1, cost: 1000)]),
  ];

  test('every medicine sold, once each: units, bills and money; cancelled bills left out', () {
    final rows = {for (final r in MedicineSales.build(sales)) r.medicineId: r};
    expect(rows.keys.toSet(), {'dolo', 'pan', 'aqua'});
    expect((rows['dolo']!.units, rows['dolo']!.bills, rows['dolo']!.valuePaise), (60, 2, 12000));
    expect((rows['aqua']!.units, rows['aqua']!.bills, rows['aqua']!.profitPaise), (310, 1, 1657089 - 1000));
  });

  test('returns in the period come off units and money; a medicine fully returned drops out', () {
    final rows = {
      for (final r in MedicineSales.build(sales, returns: [back('dolo', 20, 4000, 133), back('pan', 15, 1000, 600)])) r.medicineId: r
    };
    expect((rows['dolo']!.units, rows['dolo']!.valuePaise, rows['dolo']!.costPaise), (40, 8000, 300 - 133));
    expect(rows.containsKey('pan'), isFalse, reason: 'all of it came back');
  });

  test('sorting by amount, by packs sold and by name; searching by name', () {
    final rows = MedicineSales.build(sales);
    expect(MedicineSales.byAmount(rows).map((r) => r.medicineId), ['aqua', 'dolo', 'pan']);
    // dolo: 60 tablets = 4 strips; pan: 15 bottles; aqua: 310 bottles.
    expect(MedicineSales.byUnits(rows).map((r) => r.medicineId), ['aqua', 'pan', 'dolo']);
    expect(MedicineSales.byName(rows).map((r) => r.medicineId), ['aqua', 'dolo', 'pan']);
    expect(MedicineSales.search(rows, ' DOL ').map((r) => r.medicineId), ['dolo']);
    expect(MedicineSales.search(rows, '').length, 3);
    expect(MedicineSales.search(rows, 'zzz'), isEmpty);
  });
}
