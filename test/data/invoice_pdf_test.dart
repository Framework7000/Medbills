import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/models/store_profile.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/platform/invoice_pdf.dart';
import 'package:pdf/pdf.dart';

SaleInvoice _sale({int lines = 3, bool cancelled = false, String customer = 'Walk-in Customer'}) {
  final items = [
    for (var i = 0; i < lines; i++)
      SaleLine(
        medicineId: 'm$i',
        batchId: 'b$i',
        name: 'Medicine $i 500 mg Tablet',
        batchNumber: 'LONGBATCHNO$i',
        expiryDate: DateTime(2028, 6, 30),
        hsnCode: '300490',
        gstRate: i.isEven ? 5 : 18,
        scheduleType: ScheduleType.scheduleH,
        unitsPerPack: 10,
        quantity: 25,
        mrpPaise: 10000,
        lineTotalPaise: 24000,
        costPaise: 15000,
        mrpLinePaise: 25000,
        ratePaise: 9600,
      ),
  ];
  final gross = items.fold<int>(0, (s, l) => s + l.lineTotalPaise);
  return SaleInvoice(
    id: 's1',
    storeId: 'store_test',
    invoiceNumber: 'INV/26-27/00001',
    customerName: customer,
    customerPhone: '9800000000',
    lines: items,
    slabs: BillingCalculator.summarise([for (final l in items) l.billLine]).slabs,
    grossPaise: gross,
    payablePaise: gross,
    paymentMode: PaymentMode.cash,
    status: cancelled ? SaleStatus.cancelled : SaleStatus.completed,
    cancellationReason: cancelled ? 'Wrong bill' : null,
    cancelledByName: cancelled ? 'Owner' : null,
    createdBy: 'u1',
    createdByName: 'Owner',
    createdAt: DateTime(2026, 12, 22, 18, 30),
  );
}

const _store = StoreProfile(
  storeId: 'store_test',
  name: 'Demo Medical Store',
  addressLine: 'Main Road',
  city: 'Jabalpur',
  state: 'Madhya Pradesh',
  phone: '0761 000000',
  gstin: '23ABCDE1234F1Z5',
);

/// The page sizes written into a PDF file.
List<(double, double)> _pages(List<int> pdf) => [
      for (final m in RegExp(r'/MediaBox\s*\[\s*0 0 (\S+) (\S+?)\s*\]').allMatches(String.fromCharCodes(pdf)))
        (double.parse(m[1]!), double.parse(m[2]!)),
    ];

void main() {
  testWidgets('the 80 mm receipt is one page, exactly as long as the bill', (t) async {
    await t.runAsync(() async {
      final short = _pages(await InvoicePdf.build(_sale(lines: 1), _store, paper: InvoicePaper.thermal80));
      final long = _pages(await InvoicePdf.build(_sale(lines: 60), _store, paper: InvoicePaper.thermal80));
      for (final pages in [short, long]) {
        expect(pages, hasLength(1));
        expect(pages.single.$1, closeTo(80 * PdfPageFormat.mm, 0.1));
        expect(pages.single.$2.isFinite, isTrue);
      }
      expect(short.single.$2, greaterThan(100));
      expect(long.single.$2, greaterThan(short.single.$2 + 59 * 15));

      // The printer is told that same size (Windows cannot take "endless").
      final format = await InvoicePdf.receiptFormat(_sale(lines: 60), _store);
      expect(format.width, closeTo(80 * PdfPageFormat.mm, 0.1));
      expect(format.height, closeTo(long.single.$2, 0.1));
    });
  });

  testWidgets('A4 bills: long, cancelled and with a Hindi name', (t) async {
    await t.runAsync(() async {
      for (final sale in [_sale(), _sale(lines: 60), _sale(cancelled: true), _sale(customer: 'रमेश पटेल')]) {
        final pages = _pages(await InvoicePdf.build(sale, _store));
        expect(pages.length, sale.lines.length > 20 ? greaterThan(1) : 1);
        expect(pages.first.$1, closeTo(PdfPageFormat.a4.width, 0.1));
        expect(pages.first.$2, closeTo(PdfPageFormat.a4.height, 0.1));
      }
    });
  });
}
