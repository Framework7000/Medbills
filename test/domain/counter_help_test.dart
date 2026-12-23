import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/medicine.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/models/scan_link.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/billing_calculator.dart';
import 'package:nuskha_pms/domain/services/cash_change.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/known_customer.dart';
import 'package:nuskha_pms/domain/services/known_doctors.dart';
import 'package:nuskha_pms/domain/services/saved_once.dart';
import 'package:nuskha_pms/domain/services/sell_again.dart';
import 'package:nuskha_pms/domain/services/sent_items.dart';
import 'package:nuskha_pms/domain/services/stock_summary.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart' show facts;

import '../support/fixtures.dart';

final _now = DateTime(2026, 12, 23, 18, 30);

SaleLine _line(String id, int units, {String batch = '', int perPack = 15, String? name}) => SaleLine(
      medicineId: id,
      batchId: '$id$batch',
      name: name ?? id,
      batchNumber: 'B1',
      expiryDate: DateTime(2028),
      hsnCode: '3004',
      gstRate: 12,
      scheduleType: ScheduleType.otc,
      unitsPerPack: perPack,
      quantity: units,
      mrpPaise: 3000,
      lineTotalPaise: 200 * units,
      costPaise: 100 * units,
    );

SaleInvoice _sale(
  String id, {
  List<SaleLine>? lines,
  String name = '',
  String phone = '',
  DateTime? at,
  SaleStatus status = SaleStatus.completed,
  String? cancelled,
  List<int> returned = const [],
  PrescriptionRecord? prescription,
}) =>
    SaleInvoice(
      id: id,
      storeId: storeId,
      invoiceNumber: 'INV-$id',
      createdAt: at ?? _now,
      createdBy: 'u',
      createdByName: 'Yash',
      status: status,
      cancellationReason: cancelled,
      customerName: name.isEmpty ? SaleInvoice.walkIn : name,
      customerPhone: phone,
      paymentMode: PaymentMode.cash,
      lines: lines ?? [_line('dolo', 15)],
      slabs: const [],
      grossPaise: 3000,
      payablePaise: 3000,
      returnedUnits: returned,
      prescription: prescription,
    );

void main() {
  group('Bill again', () {
    Map<String, StockSummary> stock(Map<String, int> units, {Medicine? dolo}) => StockSummary.index([
          dolo ?? medicine('dolo'),
          medicine('pan', name: 'Pan 40', unitsPerPack: 10),
          medicine('odd', name: 'Odd', schedule: ScheduleType.unknown),
        ], [
          for (final e in units.entries) batch(e.key, 'B1', expiry: DateTime(2028), quantity: e.value),
        ], _now);

    test('takes the same quantities from the stock there is now, batches of one medicine together', () {
      final plan = SellAgain.plan(
        _sale('1', lines: [_line('dolo', 15), _line('pan', 10, perPack: 10), _line('dolo', 5, batch: 'x')]),
        stock({'dolo': 100, 'pan': 100}),
      );
      expect([for (final i in plan.items) (i.stock.medicine.id, i.units)], [('dolo', 20), ('pan', 10)]);
      expect(plan.notes, isEmpty);
    });

    test('says what is short, gone or not sellable, and leaves out what was brought back', () {
      final plan = SellAgain.plan(
        _sale('1',
            lines: [_line('dolo', 30), _line('pan', 10, perPack: 10), _line('gone', 5, name: 'Old Syrup'), _line('odd', 1), _line('pan', 20, perPack: 10, batch: 'y')],
            returned: [0, 10, 0, 0, 20]),
        stock({'dolo': 20, 'pan': 100, 'odd': 5}),
      );
      expect([for (final i in plan.items) (i.stock.medicine.id, i.units)], [('dolo', 20)]);
      expect(plan.notes, [
        'Dolo 650: only 1 × 15 + 5 left',
        'Old Syrup: no longer in the stock list',
        'Odd: its schedule must be set in Stock first',
      ]);
    });

    test('a pack size corrected since is counted in today\'s units; an empty shelf is said', () {
      // The bottle was once stored as 60 (ml): one bottle is one bottle.
      final plan = SellAgain.plan(
        _sale('1', lines: [_line('dolo', 60, perPack: 60), _line('pan', 10, perPack: 10)]),
        stock({'dolo': 5}, dolo: medicine('dolo', unitsPerPack: 1).copyWith(previousUnitsPerPack: 60)),
      );
      expect([for (final i in plan.items) i.units], [1]);
      expect(plan.notes, ['Pan 40: out of stock']);
    });
  });

  group('Known customer', () {
    test('ten digits, however the number was typed', () {
      for (final typed in ['9876543210', '09876543210', '919876543210', '+91 98765 43210', ' 98765-43210 ']) {
        expect(KnownCustomer.mobileOf(typed), '9876543210', reason: typed);
      }
      for (final typed in ['', '98765', '987654321012', '1234567890123']) {
        expect(KnownCustomer.mobileOf(typed), isNull, reason: typed);
      }
      expect(KnownCustomer.spellings('+91 9876543210'), containsAll(['9876543210', '+919876543210', '+91 98765 43210']));
      expect(KnownCustomer.spellings('98765'), isEmpty);
    });

    test('the latest bill and name; cancelled and replaced bills are none', () {
      final bills = [
        _sale('1', name: 'Ramesh', phone: '9876543210', at: DateTime(2026, 11, 1)),
        _sale('2', phone: '+91 98765 43210', at: DateTime(2026, 12, 5)),
        _sale('3', name: 'Wrong', phone: '9876543210', at: DateTime(2026, 12, 9), status: SaleStatus.cancelled),
        _sale('4', name: 'Someone', phone: '9000000000', at: DateTime(2026, 12, 20)),
      ];
      final known = KnownCustomer.from(KnownCustomer.billsOf(bills, '098765 43210'))!;
      expect((known.name, known.lastBill.id, known.bills), ('Ramesh', '2', 2));
      expect(KnownCustomer.from(KnownCustomer.billsOf(bills, '9111111111')), isNull);
      expect(KnownCustomer.billsOf(bills, '98'), isEmpty);
    });
  });

  test('change: the notes a customer is likely to give, and what goes back', () {
    String text(int paise) => [for (final c in CashChange.forAmount(paise)) '${shortRupees(c.givenPaise)}:${shortRupees(c.backPaise)}'].join(' ');
    expect(text(28700), '₹300:₹13 ₹500:₹213');
    expect(text(12000), '₹150:₹30 ₹200:₹80 ₹500:₹380');
    expect(text(64250), '₹650:₹7.50 ₹700:₹57.50 ₹1,000:₹357.50');
    expect(text(50000), '', reason: 'a round amount needs no change');
    expect(text(0), '');
    expect(text(-500), '');
  });

  group('Known doctors', () {
    PrescriptionRecord rx(String doctor, String registration) =>
        PrescriptionRecord(patientName: 'P', patientPhone: '', doctorName: doctor, doctorRegistrationNumber: registration);
    final doctors = KnownDoctors.from([
      _sale('1', at: DateTime(2026, 12, 1), prescription: rx('Dr A K Sharma', 'mp-101')),
      _sale('2', at: DateTime(2026, 12, 8), prescription: rx('Dr. A.K. Sharma', 'MP-101')),
      _sale('3', at: DateTime(2026, 12, 9), prescription: rx('Neha Verma', 'MP-202')),
      _sale('4', at: DateTime(2026, 12, 10), prescription: rx('Wrong Bill', 'MP-303'), status: SaleStatus.cancelled),
      _sale('5', at: DateTime(2026, 12, 11)),
    ]);
    List<String> find(String typed) => [for (final d in KnownDoctors.matching(doctors, typed)) d.registration];

    test('each once, by registration number, the latest first', () {
      expect(doctors, [(name: 'Neha Verma', registration: 'MP-202'), (name: 'Dr. A.K. Sharma', registration: 'MP-101')]);
    });

    test('found by the start of any word or of the number; "Dr" and dots don\'t matter', () {
      expect(find(''), ['MP-202', 'MP-101']);
      expect(find('Dr. '), ['MP-202', 'MP-101']);
      expect(find('sha'), ['MP-101']);
      expect(find('dr a k sh'), ['MP-101']);
      expect(find('Dr.A.K.'), ['MP-101']);
      expect(find('verm'), ['MP-202']);
      expect(find('erma'), isEmpty);
      expect(find('mp-1'), ['MP-101']);
    });
  });

  test('Sent today: names not barcodes, how far each one came, latest first', () {
    ScanEvent scan(String id, int minutesAgo, {String? medicineId, String raw = '890', ScanEventStatus status = ScanEventStatus.pending}) =>
        ScanEvent(
          id: id,
          storeId: storeId,
          stationId: 's',
          rawBarcode: raw,
          medicineId: medicineId,
          deviceLabel: 'Phone',
          createdBy: 'u',
          createdByName: 'Yash',
          scannedAt: _now.subtract(Duration(minutes: minutesAgo)),
          status: status,
        );
    BillScan bill(String id, int minutesAgo, BillScanStatus status, {String supplier = ''}) => BillScan(
          id: id,
          storeId: storeId,
          createdAt: _now.subtract(Duration(minutes: minutesAgo)),
          createdBy: 'u',
          createdByName: 'Yash',
          status: status,
          draft: BillDraft(supplierName: supplier),
        );
    final items = SentItem.today(
      scans: [
        scan('a', 2, medicineId: 'dolo'),
        scan('b', 30, raw: '8901'),
        scan('c', 40, medicineId: 'dolo', status: ScanEventStatus.done),
        scan('d', 41, medicineId: 'gone', raw: '777', status: ScanEventStatus.cancelled),
        scan('old', 60 * 24, medicineId: 'dolo'),
      ],
      bills: [
        bill('e', 5, BillScanStatus.draft, supplier: 'Ankur Distributors'),
        bill('f', 50, BillScanStatus.received),
        bill('g', 55, BillScanStatus.discarded),
      ],
      medicines: [medicine('dolo'), medicine('pan', name: 'Pan 40').copyWith(barcode: '8901')],
      now: _now,
    );
    expect([for (final i in items) (i.id, i.name, i.state)], [
      ('a', 'Dolo 650', SentState.waiting),
      ('e', 'Ankur Distributors', SentState.toCheck),
      ('b', 'Pan 40', SentState.missed),
      ('c', 'Dolo 650', SentState.onBill),
      ('d', '777', SentState.undone),
      ('f', 'Supplier bill', SentState.received),
      ('g', 'Supplier bill', SentState.dropped),
    ]);
    expect([for (final i in items) if (i.supplierBill) i.id], ['e', 'f', 'g']);
  });

  group('A second try', () {
    test('of a bill: found, sold again after a cancel, refused after an edit', () {
      final saved = _sale('1');
      expect(SavedOnce.sale(null), isNull);
      expect(SavedOnce.sale(saved), same(saved));
      expect(SavedOnce.sale(_sale('1', status: SaleStatus.cancelled)), isNull);
      expect(() => SavedOnce.sale(_sale('1', status: SaleStatus.cancelled, cancelled: SaleInvoice.editedReason)), throwsA(isA<CheckoutException>()));
    });

    test('of a return: the same is done already, another is said', () {
      SaleReturn saved(List<ReturnLine> lines) => SaleReturn(
            id: 'r',
            storeId: storeId,
            saleId: '1',
            invoiceNumber: 'INV-1',
            createdAt: _now,
            createdBy: 'u',
            createdByName: 'Yash',
            customerName: SaleInvoice.walkIn,
            reason: '',
            refundMode: RefundMode.cash,
            lines: lines,
          );
      ReturnLine line(int index, int units, {int refund = 2000, String batch = 'b'}) => ReturnLine(
            lineIndex: index,
            medicineId: 'dolo',
            batchId: batch,
            name: 'Dolo 650',
            batchNumber: 'B1',
            unitsPerPack: 15,
            quantity: units,
            refundPaise: refund,
            costPaise: 0,
            gstRate: 12,
          );
      final fromBill = saved([line(0, 10), line(2, 5)]);
      String? again(Map<int, int> units, [RefundMode mode = RefundMode.cash]) => SavedOnce.returnProblem(fromBill, units, mode);
      expect(again({0: 10, 1: 0, 2: 5}), isNull);
      expect(again({0: 10}), contains('Dolo 650, ₹40.00 back (Cash)'));
      expect(again({0: 10, 2: 4}), isNotNull);
      expect(again({0: 10, 2: 5}, RefundMode.upi), isNotNull);

      final loose = saved([line(-1, 10, batch: 'x'), line(-1, 5, batch: 'y')]);
      String? looseAgain(List<ReturnLine> lines, [RefundMode mode = RefundMode.cash]) =>
          SavedOnce.looseReturnProblem(loose, lines, mode);
      expect(looseAgain([line(-1, 5, batch: 'y'), line(-1, 10, batch: 'x')]), isNull);
      expect(looseAgain([line(-1, 5, batch: 'y'), line(-1, 10, batch: 'x', refund: 1)]), isNotNull);
      expect(looseAgain([line(-1, 5, batch: 'y')]), isNotNull);
      expect(looseAgain([line(-1, 5, batch: 'y'), line(-1, 10, batch: 'x')], RefundMode.upi), isNotNull);
    });
  });

  test('facts break between two facts, never inside one', () {
    expect(facts(['Batch A1', null, '', 'Exp 10/28']), 'Batch\u00A0A1\u00A0· Exp\u00A010/28');
    expect(shortRupees(30000), '₹300');
    expect(shortRupees(1250), '₹12.50');
    expect(shortRupees(12345600), '₹1,23,456');
  });
}
