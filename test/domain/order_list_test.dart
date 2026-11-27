import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/purchase_record.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/order_list.dart';
import 'package:nuskha_pms/domain/services/stock_summary.dart';

import '../support/fixtures.dart';

void main() {
  final now = DateTime(2026, 11, 27);

  SaleInvoice sale(String medicineId, int units, {DateTime? at, bool cancelled = false}) => SaleInvoice(
        id: 's$medicineId$units',
        storeId: storeId,
        invoiceNumber: 'INV',
        createdAt: at ?? now.subtract(const Duration(days: 3)),
        createdBy: 'u',
        createdByName: 'U',
        customerName: 'A',
        customerPhone: '',
        paymentMode: PaymentMode.cash,
        status: cancelled ? SaleStatus.cancelled : SaleStatus.completed,
        lines: [
          SaleLine(
            medicineId: medicineId,
            batchId: 'b',
            name: medicineId,
            batchNumber: 'B',
            expiryDate: DateTime(2028),
            hsnCode: '3004',
            gstRate: 5,
            scheduleType: ScheduleType.otc,
            unitsPerPack: 15,
            quantity: units,
            mrpPaise: 3360,
            lineTotalPaise: 100,
            costPaise: 50,
          ),
        ],
        slabs: BillingCalculator.summarise([const BillLine(lineTotalPaise: 100, gstRate: 5)]).slabs,
        grossPaise: 100,
        payablePaise: 100,
      );

  PurchaseRecord bought(String medicineId, String supplier, {required DateTime at}) => PurchaseRecord(
        id: 'p$medicineId$supplier',
        storeId: storeId,
        medicineId: medicineId,
        medicineName: medicineId,
        batchId: 'b',
        batchNumber: 'B',
        expiryDate: DateTime(2028),
        unitsPerPack: 15,
        quantity: 150,
        freeQuantity: 0,
        purchasePricePaise: 2400,
        mrpPaise: 3360,
        supplierName: supplier,
        supplierInvoiceNumber: '',
        createdAt: at,
        createdBy: 'u',
        createdByName: 'U',
      );

  test('out-of-stock and low medicines, enough for a month, from their last distributor', () {
    final dolo = medicine('dolo', name: 'Dolo 650'); // strip of 15
    final pan = medicine('pan', name: 'Pan 40');
    final full = medicine('full', name: 'Plenty');
    final stock = [
      StockSummary(medicine: dolo, batches: [batch('dolo', 'A', expiry: DateTime(2028, 1, 31), quantity: 0)], asOf: now),
      StockSummary(medicine: pan, batches: [batch('pan', 'P', expiry: DateTime(2028, 1, 31), quantity: 5)], asOf: now),
      StockSummary(medicine: full, batches: [batch('full', 'F', expiry: DateTime(2028, 1, 31), quantity: 900)], asOf: now),
    ];
    final lines = OrderList.build(
      stock: stock,
      sales: [
        sale('dolo', 100), // 100 tablets in 30 days → 7 strips
        sale('dolo', 500, at: now.subtract(const Duration(days: 45))), // too old
        sale('dolo', 300, cancelled: true),
      ],
      purchases: [
        bought('dolo', 'Apna Medical Agency', at: DateTime(2026, 10, 1)),
        bought('dolo', 'Shree Ganesh Pharma', at: DateTime(2026, 11, 1)),
      ],
      now: now,
    );
    expect(lines.map((l) => l.medicine.id), contains('dolo'));
    expect(lines.map((l) => l.medicine.id), isNot(contains('full')));
    final doloLine = lines.firstWhere((l) => l.medicine.id == 'dolo');
    expect(doloLine.soldUnits, 100);
    expect(doloLine.packs, 7);
    expect(doloLine.distributor, 'Shree Ganesh Pharma', reason: 'the latest purchase');
    expect(lines.first.medicine.id, 'dolo', reason: 'what sells most comes first');

    final groups = OrderList.byDistributor(lines);
    expect(groups.keys.last, isEmpty, reason: 'unknown distributor last');
    final msg = OrderList.message(shopName: 'Yash Medical', distributor: 'Shree Ganesh Pharma', lines: groups['Shree Ganesh Pharma']!);
    expect(msg, contains('*Order — Yash Medical*'));
    expect(msg, contains('1. Dolo 650 — 7'));
  });
}
